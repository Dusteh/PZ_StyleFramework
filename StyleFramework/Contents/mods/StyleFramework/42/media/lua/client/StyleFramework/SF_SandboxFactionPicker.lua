-- Sandbox Settings Faction Picker for Style Framework NPC Apply Lists.
--
-- Any sandbox string option registered via SF.registerNpcApplyList(id, { sandboxOption = "Mod.Option" }) or
-- SF.registerSandboxFactionOption("Mod.Option") is rendered in Sandbox Settings (both the new-game
-- SandboxOptionsScreen and the in-game admin ISServerSandboxOptionsUI) as a picker widget instead of a raw
-- text box:
--   - Top row: a dropdown pre-populated with all known factions discovered from loaded NPC mods (Echoes of
--     Humanity, Project A-Life, Bandits, Knoxbound), plus a "+" button for adding a custom faction ID.
--   - Below: a scrollable list of the currently selected factions, each with its own Remove button.
--
-- The widget implements :getText() and :setText(str) so PZ's settingsToUI / settingsFromUI read and write
-- the underlying comma-separated sandbox string option seamlessly.
require "ISUI/ISPanel"
require "ISUI/ISComboBox"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextBox"

local SF = require "StyleFramework/SF_NpcFactions"

local function tr(key, fallback)
    if getTextOrNull then
        local v = getTextOrNull(key)
        if v then return v end
    elseif getText then
        return getText(key)
    end
    return fallback or key
end

local function fontHgt(font, fallback)
    local tm = getTextManager and getTextManager()
    if tm and tm.getFontHeight then
        local h = tm:getFontHeight(font)
        if type(h) == "number" and h > 0 then return h end
    end
    return fallback
end

local function measureX(font, text)
    local tm = getTextManager and getTextManager()
    if tm and tm.MeasureStringX then
        return tm:MeasureStringX(font, tostring(text or ""))
    end
    return #tostring(text or "") * 7
end

-- Selected-factions list with per-row Remove buttons -------------------------------------------------------------

local SF_SelectedFactionsList = ISScrollingListBox:derive("SF_SelectedFactionsList")

function SF_SelectedFactionsList:removeButtonRect(y, h)
    local scrollW = (self.isVScrollBarVisible and self:isVScrollBarVisible()) and 14 or 0
    local label = tr("UI_SF_NF_Remove", "Remove")
    local btnW = math.max(52, measureX(UIFont.Small, label) + 12)
    local btnH = math.max(16, h - 4)
    local btnX = self:getWidth() - scrollW - btnW - 4
    local btnY = y + math.floor((h - btnH) / 2)
    return btnX, btnY, btnW, btnH, label
end

function SF_SelectedFactionsList:doDrawItem(y, item, alt)
    local h = self.itemheight
    local w = self:getWidth()
    if alt then
        self:drawRect(0, y, w, h, 0.12, 1, 1, 1)
    else
        self:drawRect(0, y, w, h, 0.05, 1, 1, 1)
    end
    self:drawRectBorder(0, y, w, h, 0.20, 0.45, 0.45, 0.50)

    local btnX, btnY, btnW, btnH, btnLabel = self:removeButtonRect(y, h)
    local mx = self.getMouseX and self:getMouseX() or -1
    local hoveringBtn = self.mouseoverselected == item.index
        and not (self.isMouseOverScrollBar and self:isMouseOverScrollBar())
        and mx >= btnX and mx <= btnX + btnW

    -- Label (clipped cleanly before the Remove button)
    local text = tostring(item.text or "")
    local maxTextW = math.max(20, btnX - 12)
    if measureX(UIFont.Small, text) > maxTextW then
        while #text > 3 and measureX(UIFont.Small, text .. "...") > maxTextW do
            text = text:sub(1, #text - 1)
        end
        text = text .. "..."
    end
    local fh = fontHgt(UIFont.Small, 14)
    local ty = y + math.floor((h - fh) / 2)
    self:drawText(text, 6, ty, 0.94, 0.96, 1.0, 1.0, UIFont.Small)

    -- Remove button
    if hoveringBtn then
        self:drawRect(btnX, btnY, btnW, btnH, 0.85, 0.72, 0.20, 0.20)
        self:drawRectBorder(btnX, btnY, btnW, btnH, 0.95, 0.95, 0.45, 0.45)
    else
        self:drawRect(btnX, btnY, btnW, btnH, 0.65, 0.42, 0.14, 0.14)
        self:drawRectBorder(btnX, btnY, btnW, btnH, 0.75, 0.75, 0.35, 0.35)
    end
    local lw = measureX(UIFont.Small, btnLabel)
    self:drawText(btnLabel, btnX + math.floor((btnW - lw) / 2), btnY + math.floor((btnH - fh) / 2),
        1, 1, 1, 1, UIFont.Small)

    return y + h
end

function SF_SelectedFactionsList:onMouseDown(x, y)
    if not self.items or #self.items == 0 then
        return
    end
    local row = self:rowAt(x, y)
    if row and row >= 1 and row <= #self.items then
        local item = self.items[row]
        local rowY = (row - 1) * self.itemheight
        local btnX, _, btnW = self:removeButtonRect(rowY, self.itemheight)
        if x >= btnX and x <= btnX + btnW then
            if self.picker and item and item.item then
                self.picker:removeFaction(item.item.key)
            end
            return
        end
    end
    if ISScrollingListBox.onMouseDown then
        ISScrollingListBox.onMouseDown(self, x, y)
    end
end

function SF_SelectedFactionsList:onMouseWheel(del)
    if self.getScrollHeight and self:getScrollHeight() > self:getHeight() then
        return ISScrollingListBox.onMouseWheel(self, del)
    end
    return false
end

function SF_SelectedFactionsList:render()
    ISScrollingListBox.render(self)
    if not self.items or #self.items == 0 then
        local msg = tr("UI_SF_NF_NoneSelected", "No factions selected")
        local fh = fontHgt(UIFont.Small, 14)
        self:drawText(msg, 8, math.floor((self:getHeight() - fh) / 2), 0.55, 0.58, 0.64, 0.9, UIFont.Small)
    end
end

-- Main Sandbox Faction Picker control ---------------------------------------------------------------------------

SF_SandboxFactionPicker = ISPanel:derive("SF_SandboxFactionPicker")

local ROW_H = math.max(22, fontHgt(UIFont.Small, 14) + 6)
local TOP_H = math.max(24, fontHgt(UIFont.Small, 14) + 8)
local GAP = 4
local VISIBLE_ROWS = 4
local LIST_H = ROW_H * VISIBLE_ROWS + 4
local DEFAULT_HEIGHT = TOP_H + GAP + LIST_H
local CUSTOM_BTN_W = 26

function SF_SandboxFactionPicker:new(x, y, width, height, setting, tooltip)
    local w = math.max(tonumber(width) or 260, 240)
    local h = tonumber(height) or DEFAULT_HEIGHT
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.sfFactionPicker = true
    o.setting = setting
    o.tooltip = tooltip
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.selectedKeys = {}
    o.discovered = {}
    o.availableKeys = {}
    return o
end

function SF_SandboxFactionPicker:createChildren()
    ISPanel.createChildren(self)

    local comboW = math.max(120, self.width - CUSTOM_BTN_W - GAP)
    self.combo = ISComboBox:new(0, 0, comboW, TOP_H, self, SF_SandboxFactionPicker.onComboSelect)
    self.combo.font = UIFont.Small
    if self.tooltip then
        self.combo.tooltip = { defaultTooltip = self.tooltip }
    end
    self.combo:initialise()
    self:addChild(self.combo)

    self.customBtn = ISButton:new(comboW + GAP, 0, CUSTOM_BTN_W, TOP_H, "+", self,
        SF_SandboxFactionPicker.onAddCustomClick)
    self.customBtn.tooltip = tr("UI_SF_NF_AddCustomTooltip",
        "Add a custom faction ID (e.g. echoes:[KS] or alife:alife_kettle)")
    self.customBtn:initialise()
    self:addChild(self.customBtn)

    self.selectedList = SF_SelectedFactionsList:new(0, TOP_H + GAP, self.width, self.height - TOP_H - GAP)
    self.selectedList.picker = self
    self.selectedList:initialise()
    self.selectedList:instantiate()
    self.selectedList.itemheight = ROW_H
    self.selectedList.font = UIFont.Small
    self.selectedList.drawBorder = true
    self.selectedList.backgroundColor = { r = 0.06, g = 0.06, b = 0.08, a = 0.85 }
    self.selectedList.borderColor = { r = 0.4, g = 0.4, b = 0.45, a = 0.85 }
    self:addChild(self.selectedList)

    self:refreshFactions()
    if self.setting and type(self.setting.text) == "string" and self.setting.text ~= "" then
        self:setText(self.setting.text)
    end
end

function SF_SandboxFactionPicker:setWidth(w)
    ISPanel.setWidth(self, w)
    if self.combo and self.customBtn and self.selectedList then
        local comboW = math.max(120, w - CUSTOM_BTN_W - GAP)
        self.combo:setWidth(comboW)
        self.customBtn:setX(comboW + GAP)
        self.selectedList:setWidth(w)
    end
end

function SF_SandboxFactionPicker:hasFaction(key)
    local low = tostring(key or ""):lower()
    if low == "" then return false end
    for _, k in ipairs(self.selectedKeys) do
        if k:lower() == low then return true end
    end
    return false
end

function SF_SandboxFactionPicker:refreshFactions()
    self.discovered = SF.discoverNpcFactions()
    self:rebuildDropdown()
    self:rebuildSelectedList()
end

function SF_SandboxFactionPicker:rebuildDropdown()
    if not self.combo then return end
    if self.combo.clear then
        self.combo:clear()
    else
        self.combo.options = {}
    end
    self.availableKeys = {}

    local available = {}
    for _, f in ipairs(self.discovered or {}) do
        if not self:hasFaction(f.key) and not self:hasFaction(f.id) then
            available[#available + 1] = f
        end
    end

    local placeholder
    if #(self.discovered or {}) == 0 then
        placeholder = tr("UI_SF_NF_NoFactionsFound", "No known NPC factions loaded")
    elseif #available == 0 then
        placeholder = tr("UI_SF_NF_AllSelected", "All known factions selected")
    else
        placeholder = tr("UI_SF_NF_SelectFaction", "Add known faction...")
    end
    self.combo:addOption(placeholder)

    for _, f in ipairs(available) do
        local label = string.format("[%s] %s", f.kindLabel, f.name)
        self.combo:addOption(label)
        self.availableKeys[#self.availableKeys + 1] = f.key
    end
    self.combo.selected = 1
end

function SF_SandboxFactionPicker:rebuildSelectedList()
    if not self.selectedList then return end
    self.selectedList:clear()
    for _, key in ipairs(self.selectedKeys) do
        local label = SF.resolveNpcFactionLabel(key, self.discovered)
        self.selectedList:addItem(label, { key = key, label = label })
    end
end

function SF_SandboxFactionPicker:onComboSelect(combo)
    local idx = combo and combo.selected or 1
    if idx <= 1 then return end
    local key = self.availableKeys[idx - 1]
    if key then
        self:addFaction(key)
    end
    if self.combo then
        self.combo.selected = 1
    end
end

function SF_SandboxFactionPicker:onAddCustomClick()
    local sw = getCore and getCore():getScreenWidth() or 1280
    local sh = getCore and getCore():getScreenHeight() or 720
    local w, h = 380, 145
    local modal = ISTextBox:new(
        math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h,
        tr("UI_SF_NF_CustomPrompt", "Enter kind:factionId (e.g. echoes:[KS] or alife:alife_kettle):"),
        "",
        self,
        SF_SandboxFactionPicker.onAddCustomConfirm,
        nil
    )
    modal:initialise()
    modal:addToUIManager()
end

function SF_SandboxFactionPicker:onAddCustomConfirm(button)
    if not button or button.internal ~= "OK" then return end
    local raw = tostring(button.parent and button.parent.entry and button.parent.entry:getText() or "")
    for _, token in ipairs(SF.parseNpcFactionList(raw)) do
        self:addFaction(token)
    end
end

function SF_SandboxFactionPicker:addFaction(key)
    local trimmed = tostring(key or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" or self:hasFaction(trimmed) then
        return false
    end
    self.selectedKeys[#self.selectedKeys + 1] = trimmed
    self:rebuildDropdown()
    self:rebuildSelectedList()
    return true
end

function SF_SandboxFactionPicker:removeFaction(key)
    local low = tostring(key or ""):lower()
    if low == "" then return false end
    local removed = false
    for i = #self.selectedKeys, 1, -1 do
        if self.selectedKeys[i]:lower() == low then
            table.remove(self.selectedKeys, i)
            removed = true
        end
    end
    if removed then
        self:rebuildDropdown()
        self:rebuildSelectedList()
    end
    return removed
end

function SF_SandboxFactionPicker:getText()
    return SF.formatNpcFactionList(self.selectedKeys)
end

function SF_SandboxFactionPicker:setText(str)
    self.selectedKeys = SF.parseNpcFactionList(str)
    self:refreshFactions()
end

-- Sandbox screen hooks ------------------------------------------------------------------------------------------

local Picker = {}
Picker.DEFAULT_HEIGHT = DEFAULT_HEIGHT

-- 1) New-game SandboxOptionsScreen: registered options get a picker instead of the original control.
local function createControlHook(origCreate)
    return function(self, setting, tooltip)
        if type(setting) == "table" and SF.isSandboxFactionOption(setting.name) then
            local ctrl = SF_SandboxFactionPicker:new(0, 0, 280, DEFAULT_HEIGHT, setting, tooltip)
            ctrl:initialise()
            ctrl:instantiate()
            return ctrl
        end
        return origCreate(self, setting, tooltip)
    end
end

-- Right-aligns one picker control next to its label within the panel width.
local function layoutPickerControl(panel, name, panelWidth)
    local control = panel.controls and panel.controls[name]
    local label = panel.labels and panel.labels[name]
    if not (control and control.sfFactionPicker and label) then
        return
    end
    local minX = label:getX() + label:getWidth() + 12
    local rightEdge = math.min(panelWidth - 20, control:getX() + control:getWidth())
    local targetW = math.max(220, math.min(340, rightEdge - minX))
    local targetX = math.max(minX, rightEdge - targetW)
    if targetX + targetW > panelWidth - 16 then
        targetW = math.max(180, panelWidth - 16 - targetX)
    end
    control:setWidth(targetW)
    control:setX(targetX)
end

local function panelChangeHook(origPanelChange)
    return function(self)
        origPanelChange(self)
        local panel = self.currentPanel
        if not panel or not panel.settingNames then return end
        local panelWidth = panel.width or 600
        for _, name in ipairs(panel.settingNames) do
            layoutPickerControl(panel, name, panelWidth)
        end
    end
end

local function hookSandboxScreen()
    local screen = rawget(_G, "SandboxOptionsScreen")
    if type(screen) ~= "table" or type(screen.createControlForSetting) ~= "function"
        or screen.sfFactionPickerHooked then
        return false
    end
    screen.sfFactionPickerHooked = true
    screen.createControlForSetting = createControlHook(screen.createControlForSetting)
    if type(screen.onPanelChange) == "function" then
        screen.onPanelChange = panelChangeHook(screen.onPanelChange)
    end
    return true
end

-- 2) In-game Admin Sandbox Options (ISServerSandboxOptionsUI): text boxes are swapped for pickers after build.
local function shiftAdminRow(panel, settingName, shift)
    if shift == 0 then return end
    local control = panel.controls[settingName]
    local label = panel.labels and panel.labels[settingName]
    if label and label.setY then label:setY(label:getY() + shift) end
    if control and control.setY then control:setY(control:getY() + shift) end
end

-- Replaces oldControl by a picker in its host; returns the extra height the picker takes.
local function replaceAdminControl(ui, panel, settingName, oldControl)
    local host = oldControl.parent or panel
    local ox, oy = oldControl:getX(), oldControl:getY()
    local oldH = oldControl:getHeight()
    local initText = oldControl.getText and oldControl:getText() or ""
    local picker = SF_SandboxFactionPicker:new(
        ox, oy, math.max(oldControl:getWidth(), 280), DEFAULT_HEIGHT,
        { name = settingName, text = initText }, oldControl.tooltip
    )
    picker:initialise()
    picker:instantiate()
    picker:setText(initText)
    if host.removeChild then host:removeChild(oldControl) end
    host:addChild(picker)
    ui.controls[settingName] = picker
    panel.controls[settingName] = picker
    local delta = picker:getHeight() - oldH
    panel.MAX_WIDTH = math.max(panel.MAX_WIDTH or 0, picker:getRight() + 10)
    return delta
end

local function growAdminScroll(panel, page, totalShift)
    if totalShift == 0 then return end
    local host = (page and page.groupBox and panel.contents) or panel
    if host.getScrollHeight and host.setScrollHeight then
        host:setScrollHeight(host:getScrollHeight() + totalShift)
    end
end

local function adminCreatePanelHook(origAdminPanel)
    return function(self, page)
        local panel = origAdminPanel(self, page)
        if not panel or type(panel.settingNames) ~= "table" or type(panel.controls) ~= "table" then
            return panel
        end
        local totalShift = 0
        for _, settingName in ipairs(panel.settingNames) do
            shiftAdminRow(panel, settingName, totalShift)
            local oldControl = panel.controls[settingName]
            if oldControl and not oldControl.sfFactionPicker and SF.isSandboxFactionOption(settingName) then
                totalShift = totalShift + replaceAdminControl(self, panel, settingName, oldControl)
            end
        end
        growAdminScroll(panel, page, totalShift)
        return panel
    end
end

local function hookAdminUI()
    local adminUI = rawget(_G, "ISServerSandboxOptionsUI")
    if type(adminUI) ~= "table" or type(adminUI.createPanel) ~= "function" or adminUI.sfFactionPickerHooked then
        return false
    end
    adminUI.sfFactionPickerHooked = true
    adminUI.createPanel = adminCreatePanelHook(adminUI.createPanel)
    return true
end

function Picker.install()
    local screenHooked = hookSandboxScreen()
    local adminHooked = hookAdminUI()
    return screenHooked or adminHooked
end

Picker.install()
if Events then
    if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(Picker.install) end
    if Events.OnGameStart then Events.OnGameStart.Add(Picker.install) end
end

SF._SandboxFactionPicker = Picker
return SF
