-- The Styles page: one section per input, each with the ability it fires and the animation chain it plays.
--
--   Main hand: Katana   Off hand: empty
--   Fighting with: One-handed blade (Main hand)
--   Attack — action/animation chain
--     [School: Fire]        [Chain: yours]
--   Guard — action/animation chain
--     [None]                [Ready, over the shoulder]
--   Sneak — action/animation chain
--     [None]                [One hand, crouched]
--   Resting — action/animation chain
--     [None]                [Two hands, relaxed]
--   SF HK 1 — action/animation chain
--     [Arcane Bolt]         [None]
--   SF HK 2 ...  SF HK 3 ...
--   (the last-clicked selection's description and state)
--
-- - Attack's ability is the school (the chosen layer, on a focus only); its chain is the player's attack chain
--   (SF.getChain), edited in the chain editor (SF_ChainEditor.lua).
-- - Guard, sneak and rest chains are the item's poses, shown as chains of one step for now; the editor picks them.
--   Their ability buttons are placeholders until the guard's block pick and techniques land.
-- - SF HK 1..3 are the shared ability slots; the ability button opens the ability picker (the old Abilities tab,
--   folded in here) to put an ability in that slot. Their chain buttons are placeholders until techniques land.
-- - The ability and school pickers are sub-views of this page (no separate window or tab). The chain editor stays a
--   window. Everything is read and written through the public API, so another mod could build its own page the same
--   way.
require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Moves"
require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"
local SFChainEditor = require "StyleFramework/SF_ChainEditor"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local WIDTH = 460
local ROW_HGT = FONT_HGT_SMALL + 8
local LIST_HGT = ROW_HGT * 10
local DETAIL_LINES = 4
local BUTTON_HGT = FONT_HGT_SMALL + 8
local REFRESH_EVERY = 20 -- frames between re-reading what's held and chosen while the page is shown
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

local POSE_NAMES = { guard = "Guard", rest = "Rest", sneak = "Sneak", aim = "Aim" }

local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local function slotLabel(slot)
    return getText("UI_SF_Slot_" .. slot)
end

local function gripLabel(grip)
    local slot = grip and SF.GRIPS[grip]
    return slot and slotLabel(slot) or ""
end

local function heldName(item)
    return item and item:getDisplayName() or getText("UI_SF_Empty")
end

local function stepLabel(step)
    if not step then
        return "?"
    end
    local group = tr(step.group)
    return group ~= "" and (tr(step.name) .. " (" .. group .. ")") or tr(step.name)
end

local function sameSelection(a, b)
    return a ~= nil and b ~= nil and a.kind == b.kind and a.id == b.id
end

local function drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

-- Gamepad helpers (implemented to PZ B42 ISPanelJoypad conventions; untested on hardware until reported).
local function hasJoypad(playerNum)
    return JoypadState and JoypadState.players and JoypadState.players[(playerNum or 0) + 1] ~= nil
end

local function focusJoypad(playerNum, panel)
    if setJoypadFocus and hasJoypad(playerNum) then
        setJoypadFocus(playerNum, panel)
    end
end

local function moveListSelection(list, delta, isSelectable, onPick)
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

-- The items held now that a layer accepts (a focus), and the layers the player knows for them.
local function schoolLayers(player, loadout)
    local seen, list = {}, {}
    for _, item in ipairs({ loadout.primary or false, loadout.secondary or false }) do
        if item then
            for _, layer in ipairs(SF.layersFor(item)) do
                if not seen[layer.id] and SF._layerKnown(layer, player) then
                    seen[layer.id] = true
                    list[#list + 1] = layer
                end
            end
        end
    end
    return list
end

-- Reads everything the page shows, as a view table, and a key that changes whenever any of it does.
local function readView(player)
    local loadout = SF.getLoadout(player)
    local steps, source = SF.getCombo(player)
    local heavyStyle = SF.heavyStyle(player)
    local next = SF.getNextStep(player)
    local weapon = loadout.primary
    local pose, picked = SF.getGuardPose(player, weapon)
    local rest, restPicked = SF.getRestPose(player, weapon)
    local sneak, sneakPicked = SF.getSneakPose(player, weapon)
    local aim, aimPicked = SF.getAimPose(player, weapon)
    local view = {
        loadout = loadout, slots = SF.describe(player, loadout), steps = steps or {}, source = source,
        own = SF.getChain(player) ~= nil, chainName = SF.getChainName(player), heavyStyle = heavyStyle,
        defaultChain = SF.defaultChain(player, weapon), next = next, weapon = weapon,
        guardKey = SF.itemKey(weapon),
        poses = { guard = { pose = pose, picked = picked }, rest = { pose = rest, picked = restPicked },
            sneak = { pose = sneak, picked = sneakPicked }, aim = { pose = aim, picked = aimPicked } },
        layers = schoolLayers(player, loadout),
        chosen = SF.getChosenLayerId(player),
        blocks = SF.knownBlockAbilities(player), blockPick = SF.getGuardAbilityId(player),
        guardActive = SF.guardAbilityFor(player, SF.guardItem(player)),
        sneaks = SF.knownSneakAbilities and SF.knownSneakAbilities(player) or {},
        sneakPick = SF.getSneakAbilityId and SF.getSneakAbilityId(player) or nil,
        sneakActive = SF.sneakAbilityFor and SF.sneakAbilityFor(player) or nil,
    }
    local parts = { loadout.signature, tostring(source), next and next.ref or "-", pose and pose.id or "-",
        tostring(picked), rest and rest.id or "-", tostring(restPicked),
        sneak and sneak.id or "-", tostring(sneakPicked), aim and aim.id or "-", tostring(aimPicked),
        tostring(view.chosen), tostring(view.own),
        tostring(view.chainName), heavyStyle and heavyStyle.id or "-",
        view.defaultChain and table.concat(view.defaultChain, ",") or "-" }
    for _, step in ipairs(view.steps) do
        parts[#parts + 1] = step.ref
    end
    for _, layer in ipairs(view.layers) do
        parts[#parts + 1] = "L" .. layer.id
    end
    parts[#parts + 1] = "B" .. tostring(view.blockPick)
    for _, ability in ipairs(view.blocks) do
        parts[#parts + 1] = "B" .. ability.id
    end
    parts[#parts + 1] = "S" .. tostring(view.sneakPick)
    for _, ability in ipairs(view.sneaks) do
        parts[#parts + 1] = "S" .. ability.id
    end
    for slot = 1, SF.ABILITY_SLOTS do
        parts[#parts + 1] = tostring(SF.getAbilitySlotId(player, slot))
    end
    return view, table.concat(parts, "|")
end

-- The attack chain button's label: just the saved set's name, else a short source (the full text overruns the button).
local function chainButtonLabel(view)
    if view.chainName then
        return view.chainName
    elseif view.source == "player" then
        return getText("UI_SF_ChainShort_Yours")
    elseif view.source then
        return tr(SF.getStyle(view.source).name)
    end
    return getText("UI_SF_None")
end

-- The ability picker: every ability the player knows, under its mod's group; put one in the target slot (or any),
-- use it, and go back. The old Abilities tab, folded into the Styles page as a sub-view.
local SFAbilityPicker = ISPanelJoypad:derive("SFAbilityPicker")

function SFAbilityPicker:new(x, y, page)
    local o = ISPanelJoypad.new(self, x, y, WIDTH - PAD * 2, 100)
    o.page = page
    o.background = false
    o.selected = nil
    o.key = nil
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
    self.list:setOnMouseDownFunction(self, SFAbilityPicker.onSelect)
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
    -- When the target hotkey is known (opened from a SF HK row), Save/Cancel replace the slot row.
    local half = math.floor((self.width - PAD) / 2)
    self.saveButton = ISButton:new(0, row1, half, BUTTON_HGT, getText("UI_SF_Save"), self, SFAbilityPicker.onSave)
    self.saveButton:initialise()
    self:addChild(self.saveButton)
    self.cancelButton = ISButton:new(half + PAD, row1, half, BUTTON_HGT, getText("UI_SF_Cancel"), self,
        SFAbilityPicker.onCancel)
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)
    self.fullHeight = row1 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
end

function SFAbilityPicker:player()
    return self.page:player()
end

function SFAbilityPicker:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local parts = {}
    for _, ability in ipairs(SF.knownAbilities(player)) do
        parts[#parts + 1] = ability.id
    end
    parts[#parts + 1] = "|"
    for slot = 1, SF.ABILITY_SLOTS do
        parts[#parts + 1] = tostring(SF.getAbilitySlotId(player, slot))
    end
    local key = table.concat(parts, ",")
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
        return item
    end
    for _, group in ipairs(SF.getAbilityGroups()) do
        if self.group == nil or group == self.group then
            local known = SF.knownAbilities(player, group)
            if #known > 0 then
                add(tr(group), { head = true, group = group, select = { kind = "group", id = group } })
                for _, ability in ipairs(known) do
                    add(tr(ability.name), { ability = ability, group = group,
                        select = { kind = "ability", id = ability.id } })
                end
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

function SFAbilityPicker:selectedRow()
    local row = self.list.items[self.list.selected]
    return row and row.item or nil
end

function SFAbilityPicker:selectedAbility()
    local row = self:selectedRow()
    return row and row.ability or nil
end

function SFAbilityPicker:updateButtons()
    local player = self:player()
    local ability = self:selectedAbility()
    local targeted = self.slot ~= nil
    for slot, b in ipairs(self.slotButtons) do
        local here = player and ability and SF.getAbilitySlotId(player, slot) == ability.id
        b:setTitle(getText(here and "UI_SF_Abilities_ClearSlot" or "UI_SF_Abilities_SetSlot", slot))
        b:setEnable(ability ~= nil)
        b:setVisible(not targeted)
    end
    self.useButton:setEnable(ability ~= nil and player ~= nil and SF.abilityCooldownLeft(player, ability.id) <= 0)
    self.useButton:setVisible(not targeted)
    self.saveButton:setVisible(targeted)
    self.saveButton:setEnable(ability ~= nil)
    if targeted then
        self.saveButton:setTooltip(getText("UI_SF_PickerSave_tooltip", self.slot))
    end
    self.cancelButton:setVisible(targeted)
end

function SFAbilityPicker:onSelect(row)
    if row and row.select then
        self.selected = row.select
    end
    self:updateButtons()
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
    local player, ability = self:player(), self:selectedAbility()
    if player and ability then
        SF.useAbilityWithFeedback(player, ability.id)
    end
end

-- Save puts the selected ability in the known target slot (clearing it if it's already there), then goes back.
function SFAbilityPicker:onSave()
    local player, ability = self:player(), self:selectedAbility()
    if player and ability and self.slot then
        if SF.getAbilitySlotId(player, self.slot) == ability.id then
            SF.setAbilitySlot(player, self.slot, nil)
        else
            SF.setAbilitySlot(player, self.slot, ability.id)
        end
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

function SFAbilityPicker.drawRow(list, y, item)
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
    local player = picker and picker:player()
    if player then
        local left = SF.abilityCooldownLeft(player, ability.id)
        local slotText
        for slot = 1, SF.ABILITY_SLOTS do
            if SF.getAbilitySlotId(player, slot) == ability.id then
                local key = SF.abilitySlotKeyName and SF.abilitySlotKeyName(slot) or ""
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

local function wrapInto(text, color, into, width)
    local wrapped = getTextManager():WrapText(UIFont.Small, text, width)
    for line in tostring(wrapped):gmatch("[^\n]+") do
        into[#into + 1] = { text = line, color = color }
    end
    return into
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
        row = { self.saveButton, self.cancelButton }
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
    moveListSelection(self.list, -1, function(r) return r.kind == "ability" end, function(r) self:onSelect(r) end)
end

function SFAbilityPicker:onJoypadDirDown(joypadData)
    moveListSelection(self.list, 1, function(r) return r.kind == "ability" end, function(r) self:onSelect(r) end)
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

-- The Styles page itself: the per-input sections, plus the pickers as sub-views.
local SFStylePage = ISPanelJoypad:derive("SFStylePage")

function SFStylePage:new(x, y, playerNum)
    local o = ISPanelJoypad.new(self, x, y, WIDTH, 100)
    o.playerNum = playerNum
    o.background = false
    o.view = "main"
    o.mainSelected = nil
    o.key = nil
    o.countdown = 0
    return o
end

function SFStylePage:createChildren()
    ISPanelJoypad.createChildren(self)
    self.headerH = PAD + FONT_HGT_SMALL * 2 + PAD
    self.headings = {}
    self.headingsByKey = {}
    self.sectionOrder = {}
    self.mainButtons = {}
    local y = self.headerH
    local buttonW = math.floor((WIDTH - PAD * 3) / 2)
    local function section(key, headText, abilityClick, chainClick)
        local h = { y = y, text = headText, hidden = false }
        self.headings[#self.headings + 1] = h
        self.headingsByKey[key] = h
        self.sectionOrder[#self.sectionOrder + 1] = key
        local by = y + FONT_HGT_SMALL + 4
        local a = ISButton:new(PAD, by, buttonW, BUTTON_HGT, "", self, abilityClick)
        a:initialise()
        self:addChild(a)
        local c = ISButton:new(PAD * 2 + buttonW, by, buttonW, BUTTON_HGT, "", self, chainClick)
        c:initialise()
        self:addChild(c)
        self.mainButtons[key] = { ability = a, chain = c }
        y = by + BUTTON_HGT + PAD
    end
    section("attack", getText("UI_SF_Sec_Attack"), SFStylePage.onAttackAbility, SFStylePage.onAttackChain)
    section("aim", getText("UI_SF_Sec_Aim"), SFStylePage.onAimAbility, SFStylePage.onAimChain)
    section("guard", getText("UI_SF_Sec_Guard"), SFStylePage.onGuardAbility, SFStylePage.onGuardChain)
    section("sneak", getText("UI_SF_Sec_Sneak"), SFStylePage.onSneakAbility, SFStylePage.onSneakChain)
    section("rest", getText("UI_SF_Sec_Rest"), SFStylePage.onRestAbility, SFStylePage.onRestChain)
    for slot = 1, SF.ABILITY_SLOTS do
        section("hk" .. slot, getText("UI_SF_Sec_HK", "SF HK " .. slot, getText("UI_SF_Abilities_Empty")),
            function(page) page:openAbilities(slot) end, function(page) page:openTechnique(slot) end)
    end
    self.mainHeight = y
    self.abilityPicker = SFAbilityPicker:new(PAD, self.headerH, self)
    self.abilityPicker:initialise()
    self.abilityPicker:createChildren()
    self:addChild(self.abilityPicker)
    self.abilityPicker:setVisible(false)
    self.layerPicker = SFLayerPicker:new(PAD, self.headerH, self)
    self.layerPicker:initialise()
    self.layerPicker:createChildren()
    self:addChild(self.layerPicker)
    self.layerPicker:setVisible(false)
    self.blockPicker = SFBlockPicker:new(PAD, self.headerH, self)
    self.blockPicker:initialise()
    self.blockPicker:createChildren()
    self:addChild(self.blockPicker)
    self.blockPicker:setVisible(false)
    self.detailY = self.headerH + self.mainHeight + PAD
    self.fullHeight = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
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

-- Switch between the sections and the two pickers.
function SFStylePage:setView(view, slot, group)
    self.view = view
    local main = view == "main"
    for _, pair in pairs(self.mainButtons) do
        pair.ability:setVisible(main)
        pair.chain:setVisible(main)
    end
    self.abilityPicker:setVisible(view == "abilities")
    self.layerPicker:setVisible(view == "layers")
    self.blockPicker:setVisible(view == "block" or view == "sneak")
    if view == "abilities" then
        self.abilityPicker.slot = slot
        self.abilityPicker.group = group
        self.abilityPicker:refresh(true)
    elseif view == "layers" then
        self.layerPicker:refresh(true)
    elseif view == "block" or view == "sneak" then
        self.blockPicker.mode = view
        self.blockPicker:refresh(true)
    end
    if main then
        self:updateMain()
        focusJoypad(self.playerNum, self)
    else
        local h = self.mainHeight
        local sub = nil
        if view == "abilities" then
            h = self.abilityPicker.fullHeight
            sub = self.abilityPicker
        elseif view == "layers" then
            h = self.layerPicker.fullHeight
            sub = self.layerPicker
        elseif view == "block" or view == "sneak" then
            h = self.blockPicker.fullHeight
            sub = self.blockPicker
        end
        self.detailY = self.headerH + h + PAD
        self.fullHeight = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
        self:setHeight(self.fullHeight)
        if sub then focusJoypad(self.playerNum, sub) end
    end
end

function SFStylePage:openAbilities(slot, group)
    self:setView("abilities", slot, group)
end

function SFStylePage:openLayers()
    self:setView("layers")
end

function SFStylePage:openBlock()
    self:setView("block")
end

function SFStylePage:openSneak()
    self:setView("sneak")
end

function SFStylePage:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local view, key = readView(player)
    self.viewData = view
    if not force and key == self.key then
        return
    end
    self.key = key
    self:updateMain()
    if self.view == "abilities" then
        self.abilityPicker:refresh(true)
    elseif self.view == "layers" then
        self.layerPicker:refresh(true)
    elseif self.view == "block" then
        self.blockPicker:refresh(true)
    end
end

-- The section buttons' titles, enablement, and dynamic visibility/layout (hides unused left/right buttons and
-- collapses sections with nothing to pick, like School when not holding a focus or Aiming Stance with no melee weapon).
function SFStylePage:updateMain()
    local view = self.viewData or {}
    local b = self.mainButtons
    local main = self.view == "main"
    local fullW = WIDTH - PAD * 2
    local halfW = math.floor((WIDTH - PAD * 3) / 2)
    local rowVis = {}

    local hasLayers = #(view.layers or {}) > 0
    local chosenLayer = view.chosen and SF.getLayer(view.chosen)
    b.attack.ability:setTitle(chosenLayer and tr(chosenLayer.name) or getText("UI_SF_SchoolPick"))
    b.attack.ability:setEnable(hasLayers)
    b.attack.ability:setTooltip(getText("UI_SF_SchoolPick_tooltip"))
    b.attack.chain:setTitle(chainButtonLabel(view))
    b.attack.chain:setEnable(true)
    b.attack.chain:setTooltip(getText("UI_SF_Chain_tooltip"))
    rowVis.attack = { left = hasLayers, right = true }

    local hasMelee = SF.isMeleeWeapon and SF.isMeleeWeapon(view.weapon) == true
    local hasAimPoses = SF.getAimPoses and #(SF.getAimPoses()) > 0
    for _, kind in ipairs({ "aim", "guard", "sneak", "rest" }) do
        local shown = view.poses and view.poses[kind] or {}
        local showLeft = false
        local showRight = true
        if kind == "guard" then
            showLeft = #(view.blocks or {}) > 0
            b.guard.ability:setTitle(view.guardActive and tr(view.guardActive.name) or getText("UI_SF_None"))
            b.guard.ability:setEnable(showLeft)
            b.guard.ability:setTooltip(getText("UI_SF_BlockPick_tooltip"))
        elseif kind == "sneak" then
            showLeft = #(view.sneaks or {}) > 0
            b.sneak.ability:setTitle(view.sneakActive and tr(view.sneakActive.name) or getText("UI_SF_None"))
            b.sneak.ability:setEnable(showLeft)
            b.sneak.ability:setTooltip(getText("UI_SF_BlockPick_tooltip"))
        elseif kind == "aim" then
            showRight = hasMelee and hasAimPoses
        end
        b[kind].chain:setTitle(shown.pose and tr(shown.pose.name) or getText("UI_SF_" .. POSE_NAMES[kind] .. "None"))
        b[kind].chain:setEnable(showRight)
        b[kind].chain:setTooltip(getText("UI_SF_" .. POSE_NAMES[kind] .. "Pick_tooltip"))
        rowVis[kind] = { left = showLeft, right = showRight }
    end

    local player = self:player()
    for slot = 1, SF.ABILITY_SLOTS do
        local key = "hk" .. slot
        local id = player and SF.getAbilitySlotId(player, slot)
        local ability = player and SF.getAbilitySlot(player, slot)
        local what = ability and tr(ability.name)
            or (id and getText("UI_SF_Abilities_Unavailable") or getText("UI_SF_Abilities_Empty"))
        local hkHead = self.headingsByKey and self.headingsByKey[key]
        if hkHead then
            local keyName = SF.abilitySlotKeyName and SF.abilitySlotKeyName(slot) or ""
            local label = keyName ~= "" and ("[" .. keyName .. "]") or ("SF HK " .. slot)
            hkHead.text = getText("UI_SF_Sec_HK", label, what)
        end
        b[key].ability:setTitle(what)
        b[key].ability:setEnable(true)
        b[key].ability:setTooltip(getText("UI_SF_AbilityPick_tooltip"))
        local hasTech = ability ~= nil and ability.technique == true
        if hasTech then
            local chain = SF.getTechniqueChain(player, ability.id)
            b[key].chain:setTitle(getText("UI_SF_TechniqueChain", chain and #chain or 0))
            b[key].chain:setEnable(true)
            b[key].chain:setTooltip(getText("UI_SF_TechniqueChain_tooltip"))
        else
            b[key].chain:setTitle(getText("UI_SF_None"))
            b[key].chain:setEnable(false)
            b[key].chain:setTooltip(getText("UI_SF_Placeholder_tooltip"))
        end
        rowVis[key] = { left = true, right = hasTech }
    end

    -- Pack visible rows cleanly with no dead gaps or disabled placeholder buttons.
    local function placeBtn(btn, x, by, w)
        if btn.setX then btn:setX(x) else btn.x = x end
        if btn.setY then btn:setY(by) else btn.y = by end
        if btn.setWidth then btn:setWidth(w) else btn.width = w end
    end
    local y = self.headerH
    local joyRows = {}
    for _, key in ipairs(self.sectionOrder or {}) do
        local vis = rowVis[key] or { left = true, right = true }
        local head = self.headingsByKey[key]
        local pair = b[key]
        local any = vis.left or vis.right
        if head then
            head.hidden = not any
            head.y = y
        end
        if any then
            local by = y + FONT_HGT_SMALL + 4
            if vis.left and vis.right then
                placeBtn(pair.ability, PAD, by, halfW)
                placeBtn(pair.chain, PAD * 2 + halfW, by, halfW)
                joyRows[#joyRows + 1] = { pair.ability, pair.chain }
            elseif vis.left then
                placeBtn(pair.ability, PAD, by, fullW)
                joyRows[#joyRows + 1] = { pair.ability }
            else
                placeBtn(pair.chain, PAD, by, fullW)
                joyRows[#joyRows + 1] = { pair.chain }
            end
            pair.ability:setVisible(main and vis.left)
            pair.chain:setVisible(main and vis.right)
            y = by + BUTTON_HGT + PAD
        else
            pair.ability:setVisible(false)
            pair.chain:setVisible(false)
        end
    end
    setJoypadRows(self, joyRows)
    self.mainHeight = y - self.headerH
    if main then
        self.detailY = y + PAD
        self.fullHeight = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
        self:setHeight(self.fullHeight)
    end
end

-- openTechnique(slot): the chain editor on the slotted technique's chain (SF_Techniques.lua).
function SFStylePage:openTechnique(slot)
    local player = self:player()
    local ability = player and SF.getAbilitySlot(player, slot)
    if not ability or not ability.technique then
        return
    end
    self.mainSelected = { kind = "technique", slot = slot }
    SFChainEditor.open(self.playerNum, { mode = "technique", ability = ability.id },
        function() self:refresh(true) end)
end

-- Main-view clicks: open the matching picker or editor, and remember the selection for the detail lines.
function SFStylePage:onAttackAbility()
    self.mainSelected = { kind = "school" }
    self:openLayers()
end

function SFStylePage:onAttackChain()
    self.mainSelected = { kind = "chain" }
    SFChainEditor.open(self.playerNum, { mode = "chain" }, function() self:refresh(true) end)
end

function SFStylePage:onGuardAbility()
    self.mainSelected = { kind = "block" }
    self:openBlock()
end
function SFStylePage:onSneakAbility()
    self.mainSelected = { kind = "sneak" }
    self:openSneak()
end
function SFStylePage:onRestAbility() end
function SFStylePage:onAimAbility() end

function SFStylePage:onAimChain()
    self.mainSelected = { kind = "aim" }
    self:openPose("aim")
end

function SFStylePage:onGuardChain()
    self.mainSelected = { kind = "guard" }
    self:openPose("guard")
end

function SFStylePage:onSneakChain()
    self.mainSelected = { kind = "sneak" }
    self:openPose("sneak")
end

function SFStylePage:onRestChain()
    self.mainSelected = { kind = "rest" }
    self:openPose("rest")
end

function SFStylePage:openPose(kind)
    local view = self.viewData or {}
    SFChainEditor.open(self.playerNum, { mode = kind, item = view.guardKey, itemName = heldName(view.weapon) },
        function() self:refresh(true) end)
end

function SFStylePage:holdingText()
    local parts = {}
    for _, slot in ipairs(self.viewData and self.viewData.slots or {}) do
        if slot.live then
            parts[#parts + 1] = slotLabel(slot.slot) .. ": " .. heldName(slot.item)
        end
    end
    return table.concat(parts, "   ")
end

function SFStylePage:activeText()
    local parts = {}
    for _, slot in ipairs(self.viewData and self.viewData.slots or {}) do
        if slot.active then
            parts[#parts + 1] = getText("UI_SF_ActiveIn", tr(slot.active.name), slotLabel(slot.slot))
        end
    end
    if #parts == 0 then
        return getText("UI_SF_ActiveStyle_None"), false
    end
    return getText("UI_SF_ActiveStyle", table.concat(parts, ", ")), true
end

-- The detail lines for the last-clicked main selection (or the chain by default).
function SFStylePage:detailLines()
    local view = self.viewData or {}
    local sel = self.mainSelected or { kind = "chain" }
    local description, state = "", ""
    if sel.kind == "chain" then
        state = getText(view.source == "player" and "UI_SF_Detail_ChainOwn" or
            (view.source and "UI_SF_Detail_ChainStyle" or "UI_SF_Detail_ChainNone"))
        if view.next and not view.next.heavy then
            description = getText("UI_SF_StepNext", gripLabel(view.next.grip)) .. " " .. stepLabel(view.next)
        end
        local heavy = view.heavyStyle and view.heavyStyle.attacks.heavy
        if heavy then
            local names = {}
            for _, name in ipairs(heavy.combo or { heavy.move }) do
                names[#names + 1] = tostring(name)
            end
            state = state .. "  " .. getText("UI_SF_ChainHeavy", table.concat(names, " > "))
        end
    elseif POSE_NAMES[sel.kind] then
        local Name = POSE_NAMES[sel.kind]
        local shown = view.poses and view.poses[sel.kind] or {}
        description = shown.pose and tr(shown.pose.description) or ""
        if not shown.pose then
            state = getText("UI_SF_Detail_" .. Name .. "None", heldName(view.weapon))
        else
            state = getText(shown.picked and ("UI_SF_Detail_" .. Name .. "Pick") or
                ("UI_SF_Detail_" .. Name .. "Default"), heldName(view.weapon))
        end
    elseif sel.kind == "school" then
        local layer = view.chosen and SF.getLayer(view.chosen)
        description = layer and tr(layer.description) or ""
        state = getText(view.chosen and "UI_SF_Detail_SchoolOn" or "UI_SF_Detail_SchoolOff")
    elseif sel.kind == "block" then
        description = view.guardActive and tr(view.guardActive.description) or ""
        state = getText(view.blockPick and "UI_SF_Detail_BlockOn" or "UI_SF_Detail_BlockOff")
    elseif sel.kind == "technique" then
        local player = self:player()
        local ability = player and SF.getAbilitySlot(player, sel.slot)
        description = ability and tr(ability.description) or ""
        state = getText("UI_SF_Detail_Technique")
    end
    local lines = description ~= "" and wrapInto(description, COLOR.dim, {}, WIDTH - PAD * 2) or {}
    local stateLines = wrapInto(state, COLOR.text, {}, WIDTH - PAD * 2)
    while #lines > 0 and #lines + #stateLines > DETAIL_LINES do
        table.remove(lines)
    end
    for _, line in ipairs(stateLines) do
        lines[#lines + 1] = line
    end
    return lines
end

function SFStylePage:prerender()
    ISPanelJoypad.prerender(self)
    self.countdown = self.countdown - 1
    if self.countdown <= 0 then
        self.countdown = REFRESH_EVERY
        self:refresh(false)
    end
end

function SFStylePage:render()
    ISPanelJoypad.render(self)
    if not self:player() then
        return
    end
    self:drawText(self:holdingText(), PAD, PAD, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    local activeText, any = self:activeText()
    local c = any and COLOR.active or COLOR.dim
    self:drawText(activeText, PAD, PAD + FONT_HGT_SMALL, c.r, c.g, c.b, 1, UIFont.Small)
    if self.view == "main" then
        for _, head in ipairs(self.headings) do
            if not head.hidden then
                self:drawText(head.text, PAD, head.y, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
            end
        end
        for i, line in ipairs(self:detailLines()) do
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

function SFStylePage:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    if self.view == "abilities" then
        joypadData.focus = self.abilityPicker
        return
    elseif self.view == "layers" then
        joypadData.focus = self.layerPicker
        return
    elseif self.view == "block" or self.view == "sneak" then
        joypadData.focus = self.blockPicker
        return
    end
    self:updateMain()
    self.joypadIndexY = math.max(1, math.min(self.joypadIndexY or 1, #(self.joypadButtonsY or {})))
    self.joypadButtons = (self.joypadButtonsY or {})[self.joypadIndexY] or {}
    self.joypadIndex = math.max(1, math.min(self.joypadIndex or 1, math.max(1, #self.joypadButtons)))
    local btn = self.joypadButtons[self.joypadIndex]
    if btn and btn.setJoypadFocused then
        btn:setJoypadFocused(true, joypadData)
    end
end

function SFStylePage:onJoypadDown(button, joypadData)
    if Joypad and (button == Joypad.BButton or button == Joypad.LBumper or button == Joypad.RBumper) then
        if self.parent and self.parent.onJoypadDown then
            self.parent:onJoypadDown(button, joypadData)
            return
        end
        if button == Joypad.BButton then
            focusJoypad(self.playerNum, nil)
            return
        end
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

return SFStylePage
