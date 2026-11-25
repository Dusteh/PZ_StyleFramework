-- The Styles page, organised by item: every item type the player carries that can be held (and empty hands), each
-- with the ways it can be held (main hand, off hand, both hands; SF.gripsFor) and the styles the player has learned
-- for it held that way. A grip with none gets the game's default behavior, and says so.
-- Two buttons: Enable (turn the style on and make it the pick for that item held that way, whether or not it's in
-- hand now) and Disable (turn the style off, for every item; with no other style, the game's default behavior
-- An item that layers accept (an enchanted focus, say: SF_Layers.lua) has its own heading, and a Layer section under
-- its grips: the layers the player knows for it. The same two buttons become Assign (put this layer on this item)
-- and Remove. Layers are per item, so two foci of one type each have their own.
-- A third button, Chain, opens the chain editor (SF_ChainEditor.lua) for a style with attacks: four moves of the
-- player's own in place of the style's combo. The details show the chain in use.
-- It's a tab of the character info window (SF_InfoTab.lua), and like any tab it can be dragged out into a window.
--
-- It reads everything through the public API (SF.catalogue, SF.choose, SF.setEnabled), so another mod could build
-- its own page the same way.
require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Moves"
local SFChainEditor = require "StyleFramework/SF_ChainEditor"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local WIDTH = 460
local ROW_HGT = FONT_HGT_SMALL + 8
local LIST_HGT = ROW_HGT * 14
local DETAIL_LINES = 4
local BUTTON_HGT = FONT_HGT_SMALL + 8
local REFRESH_EVERY = 20 -- frames between re-reading the inventory and styles while the page is shown
local INDENT_GRIP, INDENT_STYLE = 22, 36

local COLOR = {
    item = { r = 0.85, g = 0.8, b = 0.55 },
    itemIdle = { r = 0.7, g = 0.66, b = 0.5 },
    grip = { r = 0.75, g = 0.75, b = 0.75 },
    gripHeld = { r = 0.9, g = 0.9, b = 0.9 },
    active = { r = 0.45, g = 0.9, b = 0.45 },
    pick = { r = 0.9, g = 0.85, b = 0.5 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    idle = { r = 0.6, g = 0.6, b = 0.6 },
    disabled = { r = 0.5, g = 0.5, b = 0.5 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
}

-- A style's name, group and description are translation keys or plain text.
local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local function slotLabel(slot)
    return getText("UI_SF_Slot_" .. slot)
end

local function itemName(entry)
    return entry.key == "empty" and getText("UI_SF_EmptyHands") or entry.name
end

local function heldName(item)
    return item and item:getDisplayName() or getText("UI_SF_Empty")
end

-- "Katana in the main hand", "an empty off hand": an item held a way, for the detail lines.
local function gripPhrase(entry, slot)
    if entry.key == "empty" then
        return getText("UI_SF_EmptyPhrase_" .. slot)
    end
    return getText("UI_SF_ItemPhrase_" .. slot, entry.name)
end

-- A catalogue item's grips, each with only the styles the player knows (the page lists only those).
local function knownGrips(entry)
    local grips = {}
    for _, grip in ipairs(entry.grips) do
        local styles = {}
        for _, e in ipairs(grip.entries) do
            if e.known then
                styles[#styles + 1] = e
            end
        end
        grips[#grips + 1] = { grip = grip, styles = styles }
    end
    return grips
end

local function isHeld(entry)
    for _ in pairs(entry.held) do
        return true
    end
    return false
end

local SFStylePage = ISPanelJoypad:derive("SFStylePage")

function SFStylePage:new(x, y, playerNum)
    local o = ISPanelJoypad.new(self, x, y, WIDTH, 100)
    o.playerNum = playerNum
    o.background = false
    o.selected = nil -- { kind = "style" or "layer", entry (catalogue entry id), slot, id }
    o.expanded = {}  -- catalogue entry id -> true / false; unset: expanded while held
    o.key = nil
    o.countdown = 0
    return o
end

function SFStylePage:createChildren()
    ISPanelJoypad.createChildren(self)
    local y = PAD + FONT_HGT_SMALL * 2 + PAD
    self.list = ISScrollingListBox:new(PAD, y, WIDTH - PAD * 2, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFStylePage.drawRow
    self.list:setOnMouseDownFunction(self, SFStylePage.onSelect)
    self:addChild(self.list)

    self.detailY = y + LIST_HGT + PAD
    local buttonY = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local buttonW = math.floor((WIDTH - PAD * 4) / 3)
    local function button(i, title, tooltip, onclick)
        local b = ISButton:new(PAD + (buttonW + PAD) * (i - 1), buttonY, buttonW, BUTTON_HGT, title, self, onclick)
        b:initialise()
        b:instantiate()
        b:setTooltip(tooltip)
        self:addChild(b)
        return b
    end
    self.enableButton = button(1, getText("UI_SF_Enable"), getText("UI_SF_Enable_tooltip"), SFStylePage.onEnable)
    self.disableButton = button(2, getText("UI_SF_Disable"), getText("UI_SF_Disable_tooltip"), SFStylePage.onDisable)
    self.chainButton = button(3, getText("UI_SF_Chain"), getText("UI_SF_Chain_tooltip"), SFStylePage.onChain)
    self.fullHeight = buttonY + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
    self:refresh(true)
end

function SFStylePage:player()
    local player = getSpecificPlayer(self.playerNum)
    if player and not player:isDead() then
        return player
    end
    return nil
end

function SFStylePage:isExpanded(entry)
    local set = self.expanded[entry.id]
    if set ~= nil then
        return set
    end
    return isHeld(entry)
end

local function sameSelection(a, kind, entryId, slot, id)
    return a ~= nil and a.kind == kind and a.entry == entryId and a.slot == slot and a.id == id
end

-- The selection a row stands for, or nil (headings and notes can't be selected).
local function selectionOf(row)
    if row.style then
        return { kind = "style", entry = row.entry.id, slot = row.grip.slot, id = row.style.style.id }
    elseif row.layer then
        return { kind = "layer", entry = row.entry.id, id = row.layer.layer.id }
    end
    return nil
end

local function knownLayers(entry)
    local list = {}
    for _, e in ipairs(entry.layers and entry.layers.entries or {}) do
        if e.known then
            list[#list + 1] = e
        end
    end
    return list
end

-- Rebuilds the rows when anything shown has changed: what's carried or held, the active styles, picks, or
-- what's expanded.
function SFStylePage:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local loadout = SF.getLoadout(player)
    local items = {}
    local parts = { loadout.signature }
    for _, entry in ipairs(SF.catalogue(player, loadout)) do
        local grips = knownGrips(entry)
        if #grips > 0 then
            local expanded = self:isExpanded(entry)
            items[#items + 1] = { entry = entry, grips = grips, expanded = expanded }
            parts[#parts + 1] = entry.id .. (expanded and "+" or "-") .. (entry.name or "")
            for _, g in ipairs(grips) do
                for _, e in ipairs(g.styles) do
                    parts[#parts + 1] = g.grip.slot .. e.style.id .. (e.enabled and "e" or "") ..
                        (e.active and "a" or "") .. (e.picked and "p" or "") .. (e.fits and "f" or "")
                end
            end
            for _, e in ipairs(knownLayers(entry)) do
                parts[#parts + 1] = "L" .. e.layer.id .. (e.assigned and "a" or "")
            end
        end
    end
    self.loadout = loadout
    self.slots = SF.describe(player, loadout)
    local key = table.concat(parts, "|")
    if not force and key == self.key then
        return
    end
    self.key = key

    local yScroll = self.list:getYScroll()
    self.list:clear()
    local selectedIndex, firstHeld
    for _, it in ipairs(items) do
        local entry = it.entry
        self.list:addItem(itemName(entry), { item = it })
        if it.expanded then
            for _, g in ipairs(it.grips) do
                self.list:addItem(slotLabel(g.grip.slot), { grip = g.grip, entry = entry })
                for _, e in ipairs(g.styles) do
                    local row = self.list:addItem(tr(e.style.name), { style = e, grip = g.grip, entry = entry })
                    if sameSelection(self.selected, "style", entry.id, g.grip.slot, e.style.id) then
                        selectedIndex = row.itemindex
                    end
                    -- With nothing selected yet, start on the style in use for what's held.
                    if not firstHeld and g.grip.held and e.active then
                        firstHeld = row.itemindex
                    end
                end
                if #g.styles == 0 then
                    self.list:addItem(getText("UI_SF_BaseGame"), { info = true, indent = INDENT_STYLE })
                end
            end
            if entry.layers then
                self.list:addItem(getText("UI_SF_Layer"), { layerHead = true, entry = entry })
                local known = knownLayers(entry)
                for _, e in ipairs(known) do
                    local row = self.list:addItem(tr(e.layer.name), { layer = e, entry = entry })
                    if sameSelection(self.selected, "layer", entry.id, nil, e.layer.id) then
                        selectedIndex = row.itemindex
                    end
                end
                if #known == 0 then
                    self.list:addItem(getText("UI_SF_NoLayers"), { info = true, indent = INDENT_STYLE })
                end
            end
        end
    end
    if #items == 0 then
        self.list:addItem(getText("UI_SF_NoStyles"), { info = true })
    end
    self.list.selected = selectedIndex or (not self.selected and firstHeld) or -1
    self:rememberSelection()
    self.list:setYScroll(yScroll)
    self:updateButtons()
end

-- Keeps the selection across rebuilds; a selected row hidden by collapsing its item stays remembered.
function SFStylePage:rememberSelection()
    local row = self.list.items[self.list.selected]
    local selection = row and selectionOf(row.item)
    if selection then
        self.selected = selection
    end
end

-- The selected style row: its style entry, grip and item entry (from SF.catalogue), or nil.
function SFStylePage:selectedRow()
    local row = self.list.items[self.list.selected]
    if row and row.item.style then
        return row.item.style, row.item.grip, row.item.entry
    end
    return nil
end

-- The selected layer row: its layer entry and item entry, or nil.
function SFStylePage:selectedLayer()
    local row = self.list.items[self.list.selected]
    if row and row.item.layer then
        return row.item.layer, row.item.entry
    end
    return nil
end

function SFStylePage:setButtons(kind)
    if self.buttonKind == kind then
        return
    end
    self.buttonKind = kind
    local on, off = "Enable", "Disable"
    if kind == "layer" then
        on, off = "Assign", "Remove"
    end
    self.enableButton:setTitle(getText("UI_SF_" .. on))
    self.enableButton:setTooltip(getText("UI_SF_" .. on .. "_tooltip"))
    self.disableButton:setTitle(getText("UI_SF_" .. off))
    self.disableButton:setTooltip(getText("UI_SF_" .. off .. "_tooltip"))
end

function SFStylePage:updateButtons()
    local layer = self:selectedLayer()
    if layer then
        self:setButtons("layer")
        self.enableButton:setEnable(not layer.assigned)
        self.disableButton:setEnable(layer.assigned)
        self.chainButton:setEnable(false)
        return
    end
    self:setButtons("style")
    local e = self:selectedRow()
    self.chainButton:setEnable(e ~= nil and SF.canCustomizeChain(e.style.id))
    -- Enable turns a disabled style on, or makes an enabled one the pick for this item held this way.
    self.enableButton:setEnable(e ~= nil and (not e.enabled or not e.picked))
    self.disableButton:setEnable(e ~= nil and e.enabled)
end

-- Clicking an item expands or collapses it; clicking a grip or the Layer heading does nothing. Only styles and
-- layers can be selected.
function SFStylePage:onSelect(row)
    if row.style or row.layer then
        self:rememberSelection()
        self:updateButtons()
        return
    end
    if row.item then
        self.expanded[row.item.entry.id] = not row.item.expanded
    end
    -- The click moved the list's selection onto a heading: put it back on the selected row (if still shown).
    self.list.selected = -1
    for i, r in ipairs(self.list.items) do
        local selection = selectionOf(r.item)
        if selection and self.selected and sameSelection(self.selected, selection.kind, selection.entry,
                selection.slot, selection.id) then
            self.list.selected = i
        end
    end
    if row.item then
        self:refresh(true)
    end
    self:updateButtons()
end

function SFStylePage:onEnable()
    local player = self:player()
    if not player then
        return
    end
    local layer, layerEntry = self:selectedLayer()
    if layer then
        SF.assignLayer(player, layerEntry.item, layer.layer.id)
        self:refresh(true)
        return
    end
    local e, grip, entry = self:selectedRow()
    if e then
        SF.setEnabled(player, e.style.id, true)
        SF.choose(player, grip.slot, e.style.id, entry.key)
        self:refresh(true)
    end
end

function SFStylePage:onChain()
    local e = self:selectedRow()
    if e and SF.canCustomizeChain(e.style.id) then
        SFChainEditor.open(self.playerNum, e.style.id, function()
            self:refresh(true)
        end)
    end
end

function SFStylePage:onDisable()
    local player = self:player()
    if not player then
        return
    end
    local layer, layerEntry = self:selectedLayer()
    if layer then
        SF.assignLayer(player, layerEntry.item, nil)
        self:refresh(true)
        return
    end
    local e = self:selectedRow()
    if e then
        SF.setEnabled(player, e.style.id, false)
        self:refresh(true)
    end
end

local function drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

-- Drawn as the list's doDrawItem (self is the list).
function SFStylePage.drawRow(list, y, item, alt)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    if row.info then
        list:drawText(item.text, row.indent or 6, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    if row.item then
        local it = row.item
        local held = isHeld(it.entry)
        local c = held and COLOR.item or COLOR.itemIdle
        list:drawText((it.expanded and "- " or "+ ") .. item.text, 6, textY, c.r, c.g, c.b, 1, UIFont.Small)
        if held then
            local where = {}
            for _, slot in ipairs(SF.SLOTS) do
                if it.entry.held[slot] then
                    where[#where + 1] = slotLabel(slot)
                end
            end
            drawRight(list, getText("UI_SF_HeldIn", table.concat(where, ", ")), textY, COLOR.dim)
        end
        return y + item.height
    end
    if row.layerHead then
        list:drawText(item.text, INDENT_GRIP, textY, COLOR.grip.r, COLOR.grip.g, COLOR.grip.b, 1, UIFont.Small)
        return y + item.height
    end
    if not row.style and not row.layer then
        local c = row.grip.held and COLOR.gripHeld or COLOR.grip
        list:drawText(item.text, INDENT_GRIP, textY, c.r, c.g, c.b, 1, UIFont.Small)
        return y + item.height
    end
    if list.items[list.selected] == item then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif list.mouseoverselected == item.index and list:isMouseOver() and not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
    if row.layer then
        list:drawText(item.text, INDENT_STYLE, textY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
        if row.layer.assigned then
            drawRight(list, getText("UI_SF_Status_Assigned"), textY, COLOR.active)
        end
        return y + item.height
    end
    local e = row.style
    local status, color
    if not e.enabled then
        status, color = getText("UI_SF_Status_Disabled"), COLOR.disabled
    elseif e.active then
        status, color = getText("UI_SF_Status_Active"), COLOR.active
    elseif e.picked then
        status, color = getText("UI_SF_Status_Pick"), COLOR.pick
    else
        status, color = "", COLOR.idle
    end
    local nameColor = e.enabled and COLOR.text or COLOR.disabled
    list:drawText(item.text, INDENT_STYLE, textY, nameColor.r, nameColor.g, nameColor.b, 1, UIFont.Small)
    local group = tr(e.style.group)
    if group ~= "" then
        local x = INDENT_STYLE + getTextManager():MeasureStringX(UIFont.Small, item.text) + 8
        list:drawText(group, x, textY, COLOR.disabled.r, COLOR.disabled.g, COLOR.disabled.b, 1, UIFont.Small)
    end
    if status ~= "" then
        drawRight(list, status, textY, color)
    end
    return y + item.height
end

function SFStylePage:prerender()
    ISPanelJoypad.prerender(self)
    self.countdown = self.countdown - 1
    if self.countdown <= 0 then
        self.countdown = REFRESH_EVERY
        self:refresh(false)
    end
end

-- "Main hand: Katana   Off hand: empty", or "Both hands: Katana".
function SFStylePage:holdingText()
    local parts = {}
    for _, slot in ipairs(self.slots or {}) do
        if slot.live then
            parts[#parts + 1] = slotLabel(slot.slot) .. ": " .. heldName(slot.item)
        end
    end
    return table.concat(parts, "   ")
end

function SFStylePage:activeText()
    local parts = {}
    for _, slot in ipairs(self.slots or {}) do
        if slot.active then
            parts[#parts + 1] = getText("UI_SF_ActiveIn", tr(slot.active.name), slotLabel(slot.slot))
        end
    end
    if #parts == 0 then
        return getText("UI_SF_ActiveStyle_None"), false
    end
    return getText("UI_SF_ActiveStyle", table.concat(parts, ", ")), true
end

function SFStylePage:detailLines(e, grip, entry)
    local wrapWidth = WIDTH - PAD * 2
    local function wrap(text, color, into)
        local wrapped = getTextManager():WrapText(UIFont.Small, text, wrapWidth)
        for line in tostring(wrapped):gmatch("[^\n]+") do
            into[#into + 1] = { text = line, color = color }
        end
        return into
    end
    local lines = {}
    local description = tr(e.style.description)
    if description ~= "" then
        wrap(description, COLOR.dim, lines)
    end
    local phrase = gripPhrase(entry, grip.slot)
    local state
    if not e.enabled then
        state = getText("UI_SF_Detail_Disabled")
    elseif e.active then
        state = getText("UI_SF_Detail_Active", phrase)
    elseif e.picked and grip.held then
        state = getText("UI_SF_Detail_PickNoFit", phrase)
    elseif e.picked then
        state = getText("UI_SF_Detail_Pick", phrase)
    else
        state = getText("UI_SF_Detail_NotPick", phrase)
    end
    -- The state always shows, and the chain for a style with attacks: they replace the description's last lines
    -- when space runs out.
    local stateLines = wrap(state, COLOR.text, {})
    local chainLines = {}
    local player = self:player()
    if player and e.style.attacks then
        local names = {}
        for _, id in ipairs(SF.getCombo(player, e.style)) do
            local move = SF.getMove(id)
            names[#names + 1] = move and tr(move.name) or id
        end
        local key = SF.getChain(player, e.style.id) and "UI_SF_Detail_ChainOwn" or "UI_SF_Detail_ChainStyle"
        chainLines = wrap(getText(key, table.concat(names, " > ")), COLOR.pick, {})
    end
    while #lines > 0 and #lines + #chainLines + #stateLines > DETAIL_LINES do
        table.remove(lines)
    end
    for _, line in ipairs(chainLines) do
        lines[#lines + 1] = line
    end
    for _, line in ipairs(stateLines) do
        lines[#lines + 1] = line
    end
    return lines
end

local function wrapInto(text, color, into)
    local wrapped = getTextManager():WrapText(UIFont.Small, text, WIDTH - PAD * 2)
    for line in tostring(wrapped):gmatch("[^\n]+") do
        into[#into + 1] = { text = line, color = color }
    end
    return into
end

function SFStylePage:layerDetailLines(e, entry)
    local lines = {}
    local description = tr(e.layer.description)
    if description ~= "" then
        wrapInto(description, COLOR.dim, lines)
    end
    local state = getText(e.assigned and "UI_SF_Detail_LayerOn" or "UI_SF_Detail_LayerOff", entry.name)
    local stateLines = wrapInto(state, COLOR.text, {})
    while #lines > 0 and #lines + #stateLines > DETAIL_LINES do
        table.remove(lines)
    end
    for _, line in ipairs(stateLines) do
        lines[#lines + 1] = line
    end
    return lines
end

function SFStylePage:render()
    ISPanelJoypad.render(self)
    local player = self:player()
    if not player then
        return
    end
    self:drawText(self:holdingText(), PAD, PAD, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    local activeText, any = self:activeText()
    local c = any and COLOR.active or COLOR.dim
    self:drawText(activeText, PAD, PAD + FONT_HGT_SMALL, c.r, c.g, c.b, 1, UIFont.Small)

    local lines
    local layer, layerEntry = self:selectedLayer()
    if layer then
        lines = self:layerDetailLines(layer, layerEntry)
    else
        local e, grip, entry = self:selectedRow()
        lines = e and self:detailLines(e, grip, entry) or nil
    end
    if lines then
        for i, line in ipairs(lines) do
            self:drawText(line.text, PAD, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
                line.color.b, 1, UIFont.Small)
        end
    end
    -- Like the game's own tabs, the page sets its window's size while it's shown: wide enough for the page and for
    -- every tab, so the tab bar doesn't scroll the first tabs out of sight.
    local tabsWidth = 0
    for _, view in ipairs(self.parent and self.parent.viewList or {}) do
        tabsWidth = tabsWidth + (view.tabWidth or 0)
    end
    self:setWidthAndParentWidth(math.max(self.width, WIDTH, tabsWidth + PAD))
    self:setHeightAndParentHeight(self.fullHeight)
end

return SFStylePage
