-- The Abilities tab of the character info window (SF_InfoTab.lua, added once any mod registers an ability): the
-- shared slots and their keys, and every ability the player knows, under its mod's group.
--
--   Slots   1 [,]: Arcane Bolt    2 [.]: empty    3 [/]: Mend
--   Awakened: Spells
--     Arcane Bolt                                  Slot 1
--     Ward                                         Recharging: 3.2s
--     Mend                                         Slot 3
--   (the selected ability's description, cost and cooldown)
--   [Slot 1] [Slot 2] [Slot 3] [Use]
--   [Open Spellbook]           [Open Abilities]
--
-- A slot button puts the selected ability in that slot (Clear when it's already there). Open <book> opens the
-- selected group's book (SF.registerAbilityGroup; by default the Abilities window on that group), Open Abilities the
-- window on everything. Built only on the public API.
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_AbilityWindow"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local WIDTH = 460
local ROW_HGT = FONT_HGT_SMALL + 8
local LIST_HGT = ROW_HGT * 12
local DETAIL_LINES = 4
local BUTTON_HGT = FONT_HGT_SMALL + 8
local REFRESH_EVERY = 20
local INDENT = 22

local COLOR = {
    head = { r = 0.85, g = 0.8, b = 0.55 },
    active = { r = 0.45, g = 0.9, b = 0.45 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    idle = { r = 0.6, g = 0.6, b = 0.6 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    warn = { r = 0.9, g = 0.6, b = 0.4 },
}

local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local SFAbilityPage = ISPanelJoypad:derive("SFAbilityPage")

function SFAbilityPage:new(x, y, playerNum)
    local o = ISPanelJoypad.new(self, x, y, WIDTH, 100)
    o.playerNum = playerNum
    o.background = false
    o.selected = nil -- { kind = "ability" | "group", id }
    o.key = nil
    o.countdown = 0
    return o
end

function SFAbilityPage:player()
    local player = getSpecificPlayer(self.playerNum)
    if player and not player:isDead() then
        return player
    end
    return nil
end

function SFAbilityPage:createChildren()
    ISPanelJoypad.createChildren(self)
    local y = PAD + FONT_HGT_SMALL * 2 + PAD
    self.list = ISScrollingListBox:new(PAD, y, WIDTH - PAD * 2, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFAbilityPage.drawRow
    self.list:setOnMouseDownFunction(self, SFAbilityPage.onSelect)
    self:addChild(self.list)

    self.detailY = y + LIST_HGT + PAD
    local function button(x, by, w, onclick)
        local b = ISButton:new(x, by, w, BUTTON_HGT, "", self, onclick)
        b:initialise()
        b:instantiate()
        self:addChild(b)
        return b
    end
    -- Slot 1..N and Use, then the books.
    local row1 = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local count = SF.ABILITY_SLOTS + 1
    local w = math.floor((WIDTH - PAD * (count + 1)) / count)
    self.slotButtons = {}
    for slot = 1, SF.ABILITY_SLOTS do
        local b = button(PAD + (w + PAD) * (slot - 1), row1, w, SFAbilityPage.onSlot)
        b.slot = slot
        self.slotButtons[slot] = b
    end
    self.useButton = button(PAD + (w + PAD) * SF.ABILITY_SLOTS, row1, w, SFAbilityPage.onUse)
    self.useButton:setTitle(getText("UI_SF_Abilities_Use"))
    local row2 = row1 + BUTTON_HGT + PAD
    local half = math.floor((WIDTH - PAD * 3) / 2)
    self.bookButton = button(PAD, row2, half, SFAbilityPage.onBook)
    self.allButton = button(PAD * 2 + half, row2, half, SFAbilityPage.onAll)
    self.allButton:setTitle(getText("UI_SF_Abilities_OpenAll"))
    self.fullHeight = row2 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
    self:refresh(true)
end

local function sameSelection(a, b)
    return a ~= nil and b ~= nil and a.kind == b.kind and a.id == b.id
end

-- What the list shows changes when what's known or slotted does.
local function viewKey(player)
    local parts = {}
    for _, ability in ipairs(SF.knownAbilities(player)) do
        parts[#parts + 1] = ability.id
    end
    parts[#parts + 1] = "|"
    for slot = 1, SF.ABILITY_SLOTS do
        parts[#parts + 1] = tostring(SF.getAbilitySlotId(player, slot))
    end
    return table.concat(parts, ",")
end

function SFAbilityPage:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local key = viewKey(player)
    if not force and key == self.key then
        self:updateButtons()
        return
    end
    self.key = key
    local list = self.list
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = -1
    local first
    local function add(text, row)
        local item = list:addItem(text, row)
        if row.select and sameSelection(row.select, self.selected) then
            list.selected = item.itemindex
        end
        if not first and row.select and row.select.kind == "ability" then
            first = { select = row.select, index = item.itemindex }
        end
    end
    for _, group in ipairs(SF.getAbilityGroups()) do
        local known = SF.knownAbilities(player, group)
        if #known > 0 then
            add(tr(group), { head = true, group = group, select = { kind = "group", id = group } })
            for _, ability in ipairs(known) do
                add(tr(ability.name), { ability = ability, group = group, select = { kind = "ability", id = ability.id } })
            end
        end
    end
    if #list.items == 0 then
        add(getText("UI_SF_Abilities_None"), { info = true })
    end
    if list.selected == -1 then
        self.selected = first and first.select or nil
        list.selected = first and first.index or -1
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

function SFAbilityPage:selectedRow()
    local row = self.list.items[self.list.selected]
    return row and row.item or nil
end

function SFAbilityPage:selectedAbility()
    local row = self:selectedRow()
    return row and row.ability or nil
end

function SFAbilityPage:selectedGroup()
    local row = self:selectedRow()
    return row and row.group or nil
end

local function bookName(group)
    local book = SF.getAbilityGroup(group).book
    return book and tr(book) or tr(group)
end

function SFAbilityPage:updateButtons()
    local player = self:player()
    local ability = self:selectedAbility()
    for slot, b in ipairs(self.slotButtons) do
        local here = player and ability and SF.getAbilitySlotId(player, slot) == ability.id
        b:setTitle(getText(here and "UI_SF_Abilities_ClearSlot" or "UI_SF_Abilities_SetSlot", slot))
        b:setEnable(ability ~= nil)
    end
    self.useButton:setEnable(ability ~= nil and player ~= nil and SF.abilityCooldownLeft(player, ability.id) <= 0)
    local group = self:selectedGroup()
    self.bookButton:setTitle(group and getText("UI_SF_Abilities_OpenBook", bookName(group))
        or getText("UI_SF_Abilities_OpenBook", getText("UI_SF_Abilities_Title")))
    self.bookButton:setEnable(group ~= nil)
    self.allButton:setEnable(player ~= nil)
end

function SFAbilityPage:onSelect(row)
    if row and row.select then
        self.selected = row.select
    else
        for i, r in ipairs(self.list.items) do
            if r.item.select and sameSelection(r.item.select, self.selected) then
                self.list.selected = i
                break
            end
        end
    end
    self:updateButtons()
end

function SFAbilityPage:onSlot(button)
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
end

function SFAbilityPage:onUse()
    local player, ability = self:player(), self:selectedAbility()
    if player and ability then
        SF.useAbilityWithFeedback(player, ability.id)
    end
end

function SFAbilityPage:onBook()
    local player, group = self:player(), self:selectedGroup()
    if not player or not group then
        return
    end
    local open = SF.getAbilityGroup(group).open
    if open then
        local ok, err = pcall(open, player)
        if not ok then
            print("[StyleFramework] ability_book_failed group=" .. tostring(group) .. " error=" .. tostring(err))
        end
    else
        SF.toggleAbilities(player, group)
    end
end

function SFAbilityPage:onAll()
    local player = self:player()
    if player then
        SF.toggleAbilities(player)
    end
end

local function drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

-- Drawn as the list's doDrawItem (self is the list).
function SFAbilityPage.drawRow(list, y, item)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    local page = list.parent
    local selected = page and row.select and sameSelection(row.select, page.selected)
    if selected then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif row.select and list.mouseoverselected == item.index and list:isMouseOver() and
            not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
    if row.head then
        list:drawText(item.text, 6, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        return y + item.height
    end
    if row.info then
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    local ability = row.ability
    local c = ability.colour or {}
    list:drawText(item.text, INDENT, textY, c[1] or COLOR.text.r, c[2] or COLOR.text.g, c[3] or COLOR.text.b, 1,
        UIFont.Small)
    local player = page and page:player()
    if player then
        local left = SF.abilityCooldownLeft(player, ability.id)
        local slotText
        for slot = 1, SF.ABILITY_SLOTS do
            if SF.getAbilitySlotId(player, slot) == ability.id then
                local key = SF.abilitySlotKeyName(slot)
                slotText = getText("UI_SF_Abilities_InSlot", slot) .. (key ~= "" and " [" .. key .. "]" or "")
            end
        end
        if left > 0 then
            drawRight(list, getText("UI_SF_Ability_Recharging", string.format("%.1f", left)), textY, COLOR.warn)
        elseif slotText then
            drawRight(list, slotText, textY, COLOR.active)
        end
    end
    return y + item.height
end

-- Splits text into lines that fit the page.
local function wrap(text, into, color)
    local line = ""
    for word in tostring(text):gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if getTextManager():MeasureStringX(UIFont.Small, try) > WIDTH - PAD * 2 and line ~= "" then
            into[#into + 1] = { text = line, color = color }
            line = word
        else
            line = try
        end
    end
    if line ~= "" then
        into[#into + 1] = { text = line, color = color }
    end
end

function SFAbilityPage:detailLines()
    local player, ability = self:player(), self:selectedAbility()
    local lines = {}
    if player and ability then
        if ability.description then
            wrap(tr(ability.description), lines, COLOR.text)
        end
        local cost = SF.abilityCost(player, ability, SF.isHeavyMode(player) == true)
        local parts = {}
        for _, id in ipairs(SF._Abilities.resourceOrder()) do
            if cost[id] and cost[id] > 0 then
                parts[#parts + 1] = tr(SF.getResource(id).name) .. " " .. SF.formatResource(id, cost[id])
            end
        end
        parts[#parts + 1] = getText("UI_SF_Abilities_Cooldown", string.format("%.1f", SF.abilityCooldown(player, ability)))
        while #lines >= DETAIL_LINES do
            lines[#lines] = nil
        end
        lines[#lines + 1] = { text = table.concat(parts, "    "), color = COLOR.dim }
    elseif player and self:selectedGroup() then
        local group = self:selectedGroup()
        lines[1] = { text = getText("UI_SF_Abilities_GroupCount", #SF.knownAbilities(player, group), tr(group)),
            color = COLOR.dim }
    end
    return lines
end

function SFAbilityPage:slotsText(player)
    local parts = {}
    for slot = 1, SF.ABILITY_SLOTS do
        local id = SF.getAbilitySlotId(player, slot)
        local ability = SF.getAbilitySlot(player, slot)
        local key = SF.abilitySlotKeyName(slot)
        local what = ability and tr(ability.name)
            or (id and getText("UI_SF_Abilities_Unavailable") or getText("UI_SF_Abilities_Empty"))
        parts[#parts + 1] = tostring(slot) .. (key ~= "" and " [" .. key .. "]" or "") .. ": " .. what
    end
    return getText("UI_SF_Abilities_Slots") .. "   " .. table.concat(parts, "    ")
end

function SFAbilityPage:prerender()
    ISPanelJoypad.prerender(self)
    self.countdown = self.countdown - 1
    if self.countdown <= 0 then
        self.countdown = REFRESH_EVERY
        self:refresh(false)
    end
end

function SFAbilityPage:render()
    ISPanelJoypad.render(self)
    local player = self:player()
    if not player then
        return
    end
    self:drawText(self:slotsText(player), PAD, PAD, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    self:drawText(getText("UI_SF_Abilities_PageHint"), PAD, PAD + FONT_HGT_SMALL, COLOR.dim.r, COLOR.dim.g,
        COLOR.dim.b, 1, UIFont.Small)
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, PAD, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
    end
    -- Like the Styles page: size the window for the page and every tab while it's shown.
    local tabsWidth = 0
    for _, view in ipairs(self.parent and self.parent.viewList or {}) do
        tabsWidth = tabsWidth + (view.tabWidth or 0)
    end
    self:setWidthAndParentWidth(math.max(self.width, WIDTH, tabsWidth + PAD))
    self:setHeightAndParentHeight(self.fullHeight)
end

return SFAbilityPage
