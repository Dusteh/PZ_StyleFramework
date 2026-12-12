-- The ability picker: every ability the player knows, under its mod's group; put one in the target slot (or any),
-- use it, and go back. Opened on a slot, what's in it is picked, its group first and open; the others start folded, and
-- a click on a group (or the Save or Use button on one, for a controller) folds or opens it. The old Abilities tab,
-- folded into the Styles page (SF_StylePage.lua) as a sub-view; the page requires this module and makes one with
-- SFAbilityPicker:new(x, y, page). Loading it only defines the class.
require "StyleFramework/SF_Abilities"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"

-- The page's sizes and colours (as in SF_StylePage.lua).
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local WIDTH = 460
local ROW_HGT = FONT_HGT_SMALL + 8
local LIST_HGT = ROW_HGT * 10
local DETAIL_LINES = 4
local BUTTON_HGT = FONT_HGT_SMALL + 8
local INDENT = 22

local COLOR = {
    head = { r = 0.85, g = 0.8, b = 0.55 },
    active = { r = 0.45, g = 0.9, b = 0.45 },
    pick = { r = 0.9, g = 0.85, b = 0.5 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    idle = { r = 0.6, g = 0.6, b = 0.6 },
    disabled = { r = 0.5, g = 0.5, b = 0.5 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    warn = { r = 0.9, g = 0.6, b = 0.4 },
}

-- The page's helpers the picker uses (copies of SF_StylePage.lua's).
local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local function sameSelection(a, b)
    return a ~= nil and b ~= nil and a.kind == b.kind and a.id == b.id
end

local function drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

local function moveListSelection(list, delta, isSelectable, onPick)
    local items = list and list.items
    if not items or #items == 0 then return end
    local count = #items
    local cur = list.selected or 0
    if cur < 1 then cur = delta > 0 and 0 or 1 end -- nothing picked: down starts at the top, up at the bottom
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

local function setJoypadRows(panel, rows)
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

local function wrapInto(text, color, into, width)
    local wrapped = getTextManager():WrapText(UIFont.Small, text, width)
    for line in tostring(wrapped):gmatch("[^\n]+") do
        into[#into + 1] = { text = line, color = color }
    end
    return into
end

local SFAbilityPicker = ISPanelJoypad:derive("SFAbilityPicker")

function SFAbilityPicker:new(x, y, page)
    local o = ISPanelJoypad.new(self, x, y, WIDTH - PAD * 2, 100)
    o.page = page
    o.background = false
    o.selected = nil
    o.key = nil
    o.folds = {}    -- group -> true opened, false folded, by the player
    o.current = nil -- the group that comes first and starts open
    return o
end

function SFAbilityPicker:createChildren()
    ISPanelJoypad.createChildren(self)
    self.backButton = ISButton:new(0, 0, 90, BUTTON_HGT, getText("UI_SF_Back"), self, SFAbilityPicker.onBack)
    self.backButton:initialise()
    self:addChild(self.backButton)
    self.list = ISScrollingListBox:new(0, BUTTON_HGT + PAD, self.width, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFAbilityPicker.drawRow
    self.list:setOnMouseDownFunction(self, SFAbilityPicker.onClick)
    self:addChild(self.list)
    self.detailY = BUTTON_HGT + PAD + LIST_HGT + PAD
    local row1 = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local count = SF.ABILITY_SLOTS + 1
    local w = math.floor((self.width - PAD * (count + 1)) / count)
    self.slotButtons = {}
    for slot = 1, SF.ABILITY_SLOTS do
        local b = ISButton:new(PAD + (w + PAD) * (slot - 1), row1, w, BUTTON_HGT, "", self, SFAbilityPicker.onSlot)
        b:initialise()
        b.slot = slot
        self:addChild(b)
        self.slotButtons[slot] = b
    end
    self.useButton = ISButton:new(PAD + (w + PAD) * SF.ABILITY_SLOTS, row1, w, BUTTON_HGT,
        getText("UI_SF_Abilities_Use"), self, SFAbilityPicker.onUse)
    self.useButton:initialise()
    self:addChild(self.useButton)
    -- When the target hotkey is known (opened from a SF HK row), Save/Clear/Cancel replace the slot row.
    local third = math.floor((self.width - PAD * 2) / 3)
    self.saveButton = ISButton:new(0, row1, third, BUTTON_HGT, getText("UI_SF_Save"), self, SFAbilityPicker.onSave)
    self.saveButton:initialise()
    self:addChild(self.saveButton)
    self.clearButton = ISButton:new(third + PAD, row1, third, BUTTON_HGT, getText("UI_SF_Clear"), self,
        SFAbilityPicker.onClear)
    self.clearButton:initialise()
    self.clearButton:setTooltip(getText("UI_SF_PickerClear_tooltip"))
    self:addChild(self.clearButton)
    self.cancelButton = ISButton:new((third + PAD) * 2, row1, third, BUTTON_HGT, getText("UI_SF_Cancel"), self,
        SFAbilityPicker.onCancel)
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)
    self.fullHeight = row1 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
end

function SFAbilityPicker:player()
    return self.page:player()
end

-- The id of what's in the target slot, or nil (empty, or no target slot).
function SFAbilityPicker:assignedId()
    local player = self:player()
    if not player or not self.slot then
        return nil
    elseif self.targetItem then
        return SF.getItemAbilitySlotId(self.targetItem, self.slot, player)
    end
    return SF.getAbilitySlotId(player, self.slot)
end

function SFAbilityPicker:assign(id)
    if self.targetItem then
        SF.setItemAbilitySlot(self:player(), self.targetItem, self.slot, id)
    else
        SF.setAbilitySlot(self:player(), self.slot, id)
    end
end

-- open(slot, group, targetItem): shows the picker for a slot (of an item, when given), or for none, on one group or
-- all. What's in the slot is picked; nothing is when it's empty, so Save can't fill it by accident.
function SFAbilityPicker:open(slot, group, targetItem)
    self.slot, self.group, self.targetItem = slot, group, targetItem
    local player, assigned = self:player(), self:assignedId()
    if slot then
        self.selected = assigned and { kind = "ability", id = assigned } or nil
    end
    local ability = SF.getAbility(assigned or (player and SF.getActiveAbilityId(player)) or "")
    self.current = ability and ability.group or nil
    for _, opens in pairs({ self.current, group }) do
        self.folds[opens] = nil
    end
    self:refresh(true)
    if self.list.ensureVisible then
        self.list:ensureVisible(self.list.selected)
    end
end

-- What the rows show: the abilities known and what's in each slot; the rows are rebuilt when it changes.
local function rowsKey(player, targetItem)
    local parts = {}
    for _, ability in ipairs(SF.knownAbilities(player)) do
        parts[#parts + 1] = ability.id
    end
    parts[#parts + 1] = "|"
    if targetItem and SF.getItemAbilitySlotCount then
        local count = SF.getItemAbilitySlotCount(targetItem, player)
        parts[#parts + 1] = "item:" .. tostring(count)
        for slot = 1, count do
            parts[#parts + 1] = tostring(SF.getItemAbilitySlotId(targetItem, slot, player))
        end
    else
        for slot = 1, SF.ABILITY_SLOTS do
            parts[#parts + 1] = tostring(SF.getAbilitySlotId(player, slot))
        end
    end
    return table.concat(parts, ",")
end

-- Adds a row, selected when it's the picked one; returns the first ability row added so far (first, else this).
local function addRow(picker, text, row, first)
    local list = picker.list
    local item = list:addItem(text, row)
    if row.select and sameSelection(row.select, picker.selected) then
        list.selected = item.itemindex
    end
    if not first and row.select and row.select.kind == "ability" then
        first = { select = row.select, index = item.itemindex }
    end
    return first
end

-- The groups shown (only the picker's group when it has one) that the player knows abilities in, the current one first:
-- { { group, known = abilities }, ... }.
local function shownGroups(picker, player)
    local out = {}
    for _, group in ipairs(SF.getAbilityGroups()) do
        if picker.group == nil or group == picker.group then
            local known = SF.knownAbilities(player, group)
            if #known > 0 then
                table.insert(out, group == picker.current and 1 or #out + 1, { group = group, known = known })
            end
        end
    end
    return out
end

-- Whether a group's abilities show: as the player last left it, else only the current group's do, or the only group's.
local function isOpen(picker, group, count)
    local choice = picker.folds[group]
    if choice ~= nil then
        return choice
    end
    return count == 1 or group == picker.current
end

-- Every group's head, and its abilities when it's open, else the info row. Returns the first ability row, and whether
-- the picked ability is in one of the groups (folded or not).
local function addRows(picker, player)
    local first, offered
    local groups = shownGroups(picker, player)
    for _, g in ipairs(groups) do
        local open = isOpen(picker, g.group, #groups)
        first = addRow(picker, tr(g.group), { head = true, group = g.group, open = open,
            select = { kind = "group", id = g.group } }, first)
        for _, ability in ipairs(g.known) do
            local select = { kind = "ability", id = ability.id }
            offered = offered or sameSelection(select, picker.selected)
            if open then
                first = addRow(picker, tr(ability.name), { ability = ability, group = g.group, select = select }, first)
            end
        end
    end
    if #groups == 0 then
        first = addRow(picker, getText("UI_SF_Abilities_None"), { info = true }, first)
    end
    return first, offered
end

function SFAbilityPicker:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local key = rowsKey(player, self.targetItem)
    if not force and key == self.key then
        self:updateButtons()
        return
    end
    self.key = key
    local list = self.list
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = -1
    local first, offered = addRows(self, player)
    -- A pick in a folded group stays picked. With no pick, the first ability is, unless it's for a slot.
    if list.selected == -1 and not offered then
        if self.slot then first = nil end
        self.selected = first and first.select or nil
        list.selected = first and first.index or -1
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

-- The picked ability, also while its group is folded.
function SFAbilityPicker:selectedAbility()
    local pick = self.selected
    return pick and pick.kind == "ability" and SF.getAbility(pick.id) or nil
end

-- The row of the picked group (a controller's pick: a click on a group only folds or opens it), or nil.
function SFAbilityPicker:selectedGroup()
    local item = self.list.items[self.list.selected]
    return item and item.item.head and item.item or nil
end

function SFAbilityPicker:toggle(row)
    self.folds[row.group] = not row.open
    self:refresh(true)
end

function SFAbilityPicker:updateButtons()
    local player = self:player()
    local ability = self:selectedAbility()
    local targeted = self.slot ~= nil
    local group = self:selectedGroup()
    local fold = group and getText(group.open and "UI_SF_Abilities_Fold" or "UI_SF_Abilities_Unfold")
    for slot, b in ipairs(self.slotButtons) do
        local here = player and ability and SF.getAbilitySlotId(player, slot) == ability.id
        b:setTitle(getText(here and "UI_SF_Abilities_ClearSlot" or "UI_SF_Abilities_SetSlot", slot))
        b:setEnable(ability ~= nil)
        b:setVisible(not targeted)
    end
    self.useButton:setTitle(fold or getText("UI_SF_Abilities_Use"))
    self.useButton:setEnable(group ~= nil
        or ability ~= nil and player ~= nil and SF.abilityCooldownLeft(player, ability.id) <= 0)
    self.useButton:setVisible(not targeted)
    self.saveButton:setVisible(targeted)
    self.saveButton:setTitle(fold or getText("UI_SF_Save"))
    self.saveButton:setEnable(group ~= nil or ability ~= nil)
    self.clearButton:setVisible(targeted)
    self.clearButton:setEnable(self:assignedId() ~= nil)
    if targeted then
        if self.targetItem then
            local name = self.targetItem == SF.ACTIVE_ABILITY_TARGET and getText("UI_SF_ActiveAbility")
                or (self.targetItem == SF.EMPTY_HAND_ITEM and getText("UI_SF_EmptyHands")
                    or (type(self.targetItem) ~= "string" and self.targetItem.getDisplayName
                        and self.targetItem:getDisplayName() or ""))
            self.saveButton:setTooltip(getText("UI_SF_PickerSaveItem_tooltip", name .. " #" .. self.slot))
        else
            self.saveButton:setTooltip(getText("UI_SF_PickerSave_tooltip", self.slot))
        end
    end
    self.cancelButton:setVisible(targeted)
end

function SFAbilityPicker:onSelect(row)
    if row and row.select then
        self.selected = row.select
    end
    self:updateButtons()
end

-- A click on a row: picks an ability, or folds or opens a group (what was picked stays picked).
function SFAbilityPicker:onClick(row)
    if row and row.head then
        self:toggle(row)
    else
        self:onSelect(row)
    end
end

function SFAbilityPicker:onSlot(button)
    local player, ability = self:player(), self:selectedAbility()
    if not player or not ability then
        return
    end
    if SF.getAbilitySlotId(player, button.slot) == ability.id then
        SF.setAbilitySlot(player, button.slot, nil)
    else
        SF.setAbilitySlot(player, button.slot, ability.id)
    end
    self:refresh(true)
    self.page:refresh(true)
end

function SFAbilityPicker:onUse()
    local group = self:selectedGroup()
    if group then
        self:toggle(group)
        return
    end
    local player, ability = self:player(), self:selectedAbility()
    if player and ability then
        SF.useAbilityWithFeedback(player, ability.id)
    end
end

-- Save puts the picked ability in the target slot (nothing changes when it's already there), then goes back. On a group
-- it folds or opens it.
function SFAbilityPicker:onSave()
    local group = self:selectedGroup()
    if group then
        self:toggle(group)
        return
    end
    local ability = self:selectedAbility()
    if self:player() and ability and self.slot and self:assignedId() ~= ability.id then
        self:assign(ability.id)
        self.page:refresh(true)
    end
    self.page:setView("main")
end

-- Clear empties the target slot, then goes back.
function SFAbilityPicker:onClear()
    if self:assignedId() ~= nil then
        self:assign(nil)
        self.page:refresh(true)
    end
    self.page:setView("main")
end

function SFAbilityPicker:onCancel()
    self.page:setView("main")
end

function SFAbilityPicker:onBack()
    self.page:setView("main")
end

-- The selection behind the picked row, else the mouse-over highlight on a selectable row under the mouse.
local function drawHighlight(list, y, item, selected)
    if selected then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif item.item.select and list.mouseoverselected == item.index and list:isMouseOver() and
            not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
end

-- "In slot N [key]" for the (last) slot the ability is in (or item slot N when targeting an item), else nil.
local function slotText(player, ability, targetItem)
    local text
    if targetItem and SF.getItemAbilitySlotCount then
        local count = SF.getItemAbilitySlotCount(targetItem, player)
        for slot = 1, count do
            if SF.getItemAbilitySlotId(targetItem, slot, player) == ability.id then
                text = getText("UI_SF_Abilities_InSlot", slot)
            end
        end
        return text
    end
    for slot = 1, SF.ABILITY_SLOTS do
        if SF.getAbilitySlotId(player, slot) == ability.id then
            local key = SF.abilitySlotKeyName and SF.abilitySlotKeyName(slot) or ""
            text = getText("UI_SF_Abilities_InSlot", slot) .. (key ~= "" and " [" .. key .. "]" or "")
        end
    end
    return text
end

-- On the right of an ability's row: the seconds until it's ready, else the slot it's in.
local function drawState(list, player, ability, textY, targetItem)
    local left = SF.abilityCooldownLeft(player, ability.id)
    local inSlot = slotText(player, ability, targetItem)
    if left > 0 then
        drawRight(list, getText("UI_SF_Ability_Recharging", string.format("%.1f", left)), textY, COLOR.warn)
    elseif inSlot then
        drawRight(list, inSlot, textY, COLOR.active)
    end
end

function SFAbilityPicker.drawRow(list, y, item)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    local picker = list.parent
    drawHighlight(list, y, item, picker and row.select and sameSelection(row.select, picker.selected))
    if row.head then
        list:drawText(row.open and "-" or "+", 8, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        list:drawText(item.text, INDENT, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        return y + item.height
    end
    if row.info then
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    local ability = row.ability
    local c = ability.colour or {}
    list:drawText(item.text, INDENT * 2, textY, c[1] or COLOR.text.r, c[2] or COLOR.text.g, c[3] or COLOR.text.b, 1,
        UIFont.Small)
    local player = picker and picker:player()
    if player then
        drawState(list, player, ability, textY, picker and picker.targetItem)
    end
    return y + item.height
end

function SFAbilityPicker:detailLines()
    local player, ability = self:player(), self:selectedAbility()
    local lines = {}
    if player and ability then
        if ability.description then
            wrapInto(tr(ability.description), COLOR.text, lines, self.width)
        end
        local cost = SF.abilityCost(player, ability, SF.isHeavyMode(player) == true)
        local parts = {}
        for _, id in ipairs(SF._Abilities.resourceOrder()) do
            if cost[id] and cost[id] > 0 then
                parts[#parts + 1] = tr(SF.getResource(id).name) .. " " .. SF.formatResource(id, cost[id])
            end
        end
        parts[#parts + 1] = getText("UI_SF_Abilities_Cooldown",
            string.format("%.1f", SF.abilityCooldown(player, ability)))
        while #lines >= DETAIL_LINES do
            lines[#lines] = nil
        end
        lines[#lines + 1] = { text = table.concat(parts, "    "), color = COLOR.dim }
    end
    return lines
end

function SFAbilityPicker:render()
    ISPanelJoypad.render(self)
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, 0, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
    end
end

function SFAbilityPicker:rebuildJoypadButtons()
    local row = {}
    if self.slot then
        row = { self.saveButton, self.clearButton, self.cancelButton }
    else
        for slot = 1, SF.ABILITY_SLOTS do
            if self.slotButtons[slot] then row[#row + 1] = self.slotButtons[slot] end
        end
        if self.useButton then row[#row + 1] = self.useButton end
    end
    setJoypadRows(self, { row, { self.backButton } })
end

function SFAbilityPicker:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    self:rebuildJoypadButtons()
    self.joypadIndexY = 1
    self.joypadIndex = 1
    self.joypadButtons = self.joypadButtonsY[1] or {}
    if self.joypadButtons[1] and self.joypadButtons[1].setJoypadFocused then
        self.joypadButtons[1]:setJoypadFocused(true, joypadData)
    end
end

function SFAbilityPicker:onJoypadDirUp(joypadData)
    moveListSelection(self.list, -1, function(r) return r.select ~= nil end, function(r) self:onSelect(r) end)
end

function SFAbilityPicker:onJoypadDirDown(joypadData)
    moveListSelection(self.list, 1, function(r) return r.select ~= nil end, function(r) self:onSelect(r) end)
end

function SFAbilityPicker:onJoypadDown(button, joypadData)
    if Joypad and button == Joypad.BButton then
        if self.slot then self:onCancel() else self:onBack() end
        return
    end
    if Joypad and button == Joypad.XButton and not self.slot and self.useButton and self.useButton:isEnabled() then
        self:onUse()
        return
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

return SFAbilityPicker
