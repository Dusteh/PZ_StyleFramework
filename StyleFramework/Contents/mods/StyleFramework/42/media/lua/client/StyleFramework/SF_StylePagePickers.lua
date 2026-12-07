-- The Styles page's school and block pickers, sub-views of the page (SF_StylePage.lua requires this module and
-- makes them with Pickers.layer:new(x, y, page) and Pickers.block:new(x, y, page)). Returns { layer = SFLayerPicker,
-- block = SFBlockPicker }; loading it only defines the classes (it needs nothing from the page).
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"
local SFStyleView = require "StyleFramework/SF_StyleView"
local Common = require "StyleFramework/SF_StylePageCommon"

local FONT_HGT_SMALL, PAD, WIDTH, INDENT = Common.FONT_HGT_SMALL, Common.PAD, Common.WIDTH, Common.INDENT
local ROW_HGT, LIST_HGT, BUTTON_HGT = Common.ROW_HGT, Common.LIST_HGT, Common.BUTTON_HGT
local DETAIL_LINES, COLOR, drawRight = Common.DETAIL_LINES, Common.COLOR, Common.drawRight
local setJoypadRows, moveListSelection, wrapInto = Common.setJoypadRows, Common.moveListSelection, Common.wrapInto
local tr, sameSelection = SFStyleView.tr, SFStyleView.sameSelection

-- The school picker: the layers the held focus accepts, choose one or clear. A sub-view of the Styles page.
local SFLayerPicker = ISPanelJoypad:derive("SFLayerPicker")

function SFLayerPicker:new(x, y, page)
    local o = ISPanelJoypad.new(self, x, y, WIDTH - PAD * 2, 100)
    o.page = page
    o.background = false
    o.selected = nil
    return o
end

function SFLayerPicker:createChildren()
    ISPanelJoypad.createChildren(self)
    self.backButton = ISButton:new(0, 0, 90, BUTTON_HGT, getText("UI_SF_Back"), self, SFLayerPicker.onBack)
    self.backButton:initialise()
    self:addChild(self.backButton)
    self.list = ISScrollingListBox:new(0, BUTTON_HGT + PAD, self.width, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFLayerPicker.drawRow
    self.list:setOnMouseDownFunction(self, SFLayerPicker.onSelect)
    self:addChild(self.list)
    self.detailY = BUTTON_HGT + PAD + LIST_HGT + PAD
    local row1 = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local half = math.floor((self.width - PAD) / 2)
    self.chooseButton = ISButton:new(0, row1, half, BUTTON_HGT, getText("UI_SF_Choose"), self, SFLayerPicker.onChoose)
    self.chooseButton:initialise()
    self:addChild(self.chooseButton)
    self.clearButton = ISButton:new(half + PAD, row1, half, BUTTON_HGT, getText("UI_SF_Clear"), self,
        SFLayerPicker.onClear)
    self.clearButton:initialise()
    self:addChild(self.clearButton)
    self.fullHeight = row1 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
end

function SFLayerPicker:player()
    return self.page:player()
end

function SFLayerPicker:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local view = self.page.viewData or {}
    local list = self.list
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = -1
    for _, layer in ipairs(view.layers or {}) do
        local item = list:addItem(tr(layer.name), { layer = layer, select = { kind = "layer", id = layer.id } })
        if sameSelection(item.item.select, self.selected) then
            list.selected = item.itemindex
        end
    end
    if #list.items == 0 then
        list:addItem(getText("UI_SF_Abilities_None"), { info = true })
    end
    if list.selected == -1 and list.items[1] and list.items[1].item.select then
        self.selected = list.items[1].item.select
        list.selected = 1
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

function SFLayerPicker:selectedLayer()
    local row = self.list.items[self.list.selected]
    return row and row.item and row.item.layer or nil
end

function SFLayerPicker:updateButtons()
    local view = self.page.viewData or {}
    local layer = self:selectedLayer()
    self.chooseButton:setEnable(layer ~= nil and view.chosen ~= layer.id)
    self.clearButton:setEnable(layer ~= nil and view.chosen == layer.id)
end

function SFLayerPicker:onSelect(row)
    if row and row.select then
        self.selected = row.select
    end
    self:updateButtons()
end

function SFLayerPicker:onChoose()
    local player, layer = self:player(), self:selectedLayer()
    if player and layer then
        SF.chooseLayer(player, layer.id)
        self.page:refresh(true)
        self:refresh(true)
    end
end

function SFLayerPicker:onClear()
    local player = self:player()
    if player then
        SF.chooseLayer(player, nil)
        self.page:refresh(true)
        self:refresh(true)
    end
end

function SFLayerPicker:onBack()
    self.page:setView("main")
end

function SFLayerPicker.drawRow(list, y, item)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    local picker = list.parent
    local selected = picker and row.select and sameSelection(row.select, picker.selected)
    if selected then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif row.select and list.mouseoverselected == item.index and list:isMouseOver() and
            not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
    if row.info then
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    list:drawText(item.text, INDENT, textY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    local view = picker and picker.page.viewData or {}
    if row.layer and view.chosen == row.layer.id then
        drawRight(list, getText("UI_SF_Status_Chosen"), textY, COLOR.active)
    end
    return y + item.height
end

function SFLayerPicker:detailLines()
    local layer = self:selectedLayer()
    local view = self.page.viewData or {}
    local lines = {}
    if layer then
        if layer.description then
            wrapInto(tr(layer.description), COLOR.dim, lines, self.width)
        end
        local state = getText(view.chosen == layer.id and "UI_SF_Detail_SchoolOn" or "UI_SF_Detail_SchoolOff")
        wrapInto(state, COLOR.text, lines, self.width)
        while #lines > DETAIL_LINES do
            table.remove(lines, 1)
        end
    end
    return lines
end

function SFLayerPicker:render()
    ISPanelJoypad.render(self)
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, 0, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
    end
end

function SFLayerPicker:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    setJoypadRows(self, { { self.chooseButton, self.clearButton }, { self.backButton } })
    self.joypadIndexY, self.joypadIndex = 1, 1
    self.joypadButtons = self.joypadButtonsY[1] or {}
    if self.joypadButtons[1] and self.joypadButtons[1].setJoypadFocused then
        self.joypadButtons[1]:setJoypadFocused(true, joypadData)
    end
end

function SFLayerPicker:onJoypadDirUp(joypadData)
    moveListSelection(self.list, -1, function(r) return r.id ~= nil end, function(r) self:onSelect(r) end)
end

function SFLayerPicker:onJoypadDirDown(joypadData)
    moveListSelection(self.list, 1, function(r) return r.id ~= nil end, function(r) self:onSelect(r) end)
end

function SFLayerPicker:onJoypadDown(button, joypadData)
    if Joypad and button == Joypad.BButton then
        self:onBack()
        return
    end
    if Joypad and button == Joypad.XButton and self.clearButton and self.clearButton:isEnabled() then
        self:onClear()
        return
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

-- The block picker: the block abilities the player knows, choose one for the guard or clear. A sub-view.
local SFBlockPicker = ISPanelJoypad:derive("SFBlockPicker")

function SFBlockPicker:new(x, y, page)
    local o = ISPanelJoypad.new(self, x, y, WIDTH - PAD * 2, 100)
    o.page = page
    o.background = false
    o.selected = nil
    return o
end

function SFBlockPicker:createChildren()
    ISPanelJoypad.createChildren(self)
    self.backButton = ISButton:new(0, 0, 90, BUTTON_HGT, getText("UI_SF_Back"), self, SFBlockPicker.onBack)
    self.backButton:initialise()
    self:addChild(self.backButton)
    self.list = ISScrollingListBox:new(0, BUTTON_HGT + PAD, self.width, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFBlockPicker.drawRow
    self.list:setOnMouseDownFunction(self, SFBlockPicker.onSelect)
    self:addChild(self.list)
    self.detailY = BUTTON_HGT + PAD + LIST_HGT + PAD
    local row1 = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local half = math.floor((self.width - PAD) / 2)
    self.chooseButton = ISButton:new(0, row1, half, BUTTON_HGT, getText("UI_SF_Choose"), self, SFBlockPicker.onChoose)
    self.chooseButton:initialise()
    self:addChild(self.chooseButton)
    self.clearButton = ISButton:new(half + PAD, row1, half, BUTTON_HGT, getText("UI_SF_Clear"), self,
        SFBlockPicker.onClear)
    self.clearButton:initialise()
    self:addChild(self.clearButton)
    self.fullHeight = row1 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
end

function SFBlockPicker:player()
    return self.page:player()
end

function SFBlockPicker:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local list = self.list
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = -1
    local isSneak = self.mode == "sneak"
    local known = isSneak and (SF.knownSneakAbilities and SF.knownSneakAbilities(player) or {})
        or SF.knownBlockAbilities(player)
    for _, ability in ipairs(known) do
        local item = list:addItem(tr(ability.name),
            { ability = ability, select = { kind = self.mode or "block", id = ability.id } })
        if sameSelection(item.item.select, self.selected) then
            list.selected = item.itemindex
        end
    end
    if #list.items == 0 then
        list:addItem(getText("UI_SF_Abilities_None"), { info = true })
    end
    if list.selected == -1 and list.items[1] and list.items[1].item.select then
        self.selected = list.items[1].item.select
        list.selected = 1
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

function SFBlockPicker:selectedAbility()
    local row = self.list.items[self.list.selected]
    return row and row.item and row.item.ability or nil
end

function SFBlockPicker:currentPick(player)
    if not player then return nil end
    return self.mode == "sneak" and (SF.getSneakAbilityId and SF.getSneakAbilityId(player))
        or SF.getGuardAbilityId(player)
end

function SFBlockPicker:updateButtons()
    local player = self:player()
    local ability = self:selectedAbility()
    local pick = self:currentPick(player)
    self.chooseButton:setEnable(ability ~= nil and pick ~= ability.id)
    self.clearButton:setEnable(ability ~= nil and pick == ability.id)
end

function SFBlockPicker:onSelect(row)
    if row and row.select then
        self.selected = row.select
    end
    self:updateButtons()
end

function SFBlockPicker:onChoose()
    local player, ability = self:player(), self:selectedAbility()
    if player and ability then
        if self.mode == "sneak" then
            SF.setSneakAbility(player, ability.id)
        else
            SF.setGuardAbility(player, ability.id)
        end
        self.page:refresh(true)
        self:refresh(true)
    end
end

function SFBlockPicker:onClear()
    local player = self:player()
    if player then
        if self.mode == "sneak" then
            SF.setSneakAbility(player, nil)
        else
            SF.setGuardAbility(player, nil)
        end
        self.page:refresh(true)
        self:refresh(true)
    end
end

function SFBlockPicker:onBack()
    self.page:setView("main")
end

function SFBlockPicker.drawRow(list, y, item)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    local picker = list.parent
    local selected = picker and row.select and sameSelection(row.select, picker.selected)
    if selected then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif row.select and list.mouseoverselected == item.index and list:isMouseOver() and
            not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
    if row.info then
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    list:drawText(item.text, INDENT, textY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    local player = picker and picker:player()
    if row.ability and player and picker:currentPick(player) == row.ability.id then
        drawRight(list, getText("UI_SF_Status_Chosen"), textY, COLOR.active)
    end
    return y + item.height
end

function SFBlockPicker:detailLines()
    local ability = self:selectedAbility()
    local player = self:player()
    local lines = {}
    if ability then
        if ability.description then
            wrapInto(tr(ability.description), COLOR.dim, lines, self.width)
        end
        local pick = player and SF.getGuardAbilityId(player)
        local state = getText(pick == ability.id and "UI_SF_Detail_BlockOn" or "UI_SF_Detail_BlockOff")
        wrapInto(state, COLOR.text, lines, self.width)
        while #lines > DETAIL_LINES do
            table.remove(lines, 1)
        end
    end
    return lines
end

function SFBlockPicker:render()
    ISPanelJoypad.render(self)
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, 0, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
    end
end

function SFBlockPicker:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    setJoypadRows(self, { { self.chooseButton, self.clearButton }, { self.backButton } })
    self.joypadIndexY, self.joypadIndex = 1, 1
    self.joypadButtons = self.joypadButtonsY[1] or {}
    if self.joypadButtons[1] and self.joypadButtons[1].setJoypadFocused then
        self.joypadButtons[1]:setJoypadFocused(true, joypadData)
    end
end

function SFBlockPicker:onJoypadDirUp(joypadData)
    moveListSelection(self.list, -1, function(r) return r.id ~= nil end, function(r) self:onSelect(r) end)
end

function SFBlockPicker:onJoypadDirDown(joypadData)
    moveListSelection(self.list, 1, function(r) return r.id ~= nil end, function(r) self:onSelect(r) end)
end

function SFBlockPicker:onJoypadDown(button, joypadData)
    if Joypad and button == Joypad.BButton then
        self:onBack()
        return
    end
    if Joypad and button == Joypad.XButton and self.clearButton and self.clearButton:isEnabled() then
        self:onClear()
        return
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

return { layer = SFLayerPicker, block = SFBlockPicker }
