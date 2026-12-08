-- Unified NPC Faction Apply List UI for Style Framework:
--   Left column: each registered mod's Apply List (e.g. Photon Sword, Awakened) with active faction count.
--   Right column: scrollable checklist of all factions discovered across loaded NPC mods (Echoes of Humanity,
--   Project A-Life, Bandits, Knoxbound), with toggle-on-click, Refresh, Add Custom Faction, and Clear controls.
--
--   local SF = require "StyleFramework/SF_NpcFactions"
--   SF.openNpcFactionsUI(getSpecificPlayer(0))
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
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

SF_NpcFactionsWindow = ISCollapsableWindow:derive("SF_NpcFactionsWindow")
SF_NpcFactionsWindow.openWindows = SF_NpcFactionsWindow.openWindows or {}

function SF_NpcFactionsWindow:getSelectedList()
    if not self.modListBox or not self.modListBox.items then return nil end
    local row = self.modListBox.items[self.modListBox.selected]
    return row and row.item or nil
end

function SF_NpcFactionsWindow:refresh(selectModId)
    self.applyLists = SF.getNpcApplyLists()
    self.factions = SF.discoverNpcFactions()

    local prevId = selectModId or (self:getSelectedList() and self:getSelectedList().id)
    self.modListBox:clear()
    local selIdx = 1
    for i, def in ipairs(self.applyLists) do
        self.modListBox:addItem(tr(def.name, def.name), def)
        if prevId and def.id == prevId then
            selIdx = i
        end
    end
    self.modListBox.selected = #self.applyLists > 0 and selIdx or 0
    self:refreshFactions()
end

function SF_NpcFactionsWindow:refreshFactions()
    self.factionListBox:clear()
    local activeMod = self:getSelectedList()
    local activeSet = activeMod and SF.getNpcApplyListFactions(activeMod.id) or {}
    for _, f in ipairs(self.factions or {}) do
        self.factionListBox:addItem(f.name, {
            key = f.key,
            kind = f.kind,
            kindLabel = f.kindLabel,
            id = f.id,
            name = f.name,
            enabled = activeSet[f.key] == true,
        })
    end
    self.clearBtn:setEnable(activeMod ~= nil and SF.countNpcApplyListFactions(activeMod.id) > 0)
end

function SF_NpcFactionsWindow:onModSelect()
    self:refreshFactions()
end

function SF_NpcFactionsWindow:onFactionClick(item)
    local activeMod = self:getSelectedList()
    if not activeMod or not item then return end
    local nextOn = not item.enabled
    SF.setNpcApplyListFaction(activeMod.id, item.key, nextOn)
    item.enabled = nextOn
    self.clearBtn:setEnable(SF.countNpcApplyListFactions(activeMod.id) > 0)
end

function SF_NpcFactionsWindow:onRefreshClick()
    self:refresh()
end

function SF_NpcFactionsWindow:onClearClick()
    local activeMod = self:getSelectedList()
    if not activeMod then return end
    SF.clearNpcApplyList(activeMod.id)
    self:refreshFactions()
end

function SF_NpcFactionsWindow:onAddCustomClick()
    local modal = ISTextBox:new(
        self:getX() + 120, self:getY() + 140, 360, 145,
        tr("UI_SF_NF_CustomPrompt", "Enter kind:factionId (e.g. echoes:[KS] or alife:alife_kettle):"),
        "echoes:",
        self,
        self.onAddCustomConfirm,
        self.playerNum
    )
    modal:initialise()
    modal:addToUIManager()
end

function SF_NpcFactionsWindow:onAddCustomConfirm(button)
    if button.internal ~= "OK" then return end
    local raw = tostring(button.parent.entry:getText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local kind, fid = raw:match("^([^:]+):(.+)$")
    if not kind or not fid then return end
    local entry = SF.addCustomNpcFaction(kind, fid, fid)
    local activeMod = self:getSelectedList()
    if entry and activeMod then
        SF.setNpcApplyListFaction(activeMod.id, entry.key, true)
    end
    self:refresh(activeMod and activeMod.id or nil)
end

function SF_NpcFactionsWindow:drawModRow(y, item, alt)
    local def = item.item
    local h = self.itemheight
    local col = def.colour or { 0.55, 0.75, 1.0 }
    if self.selected == item.index then
        self:drawRect(0, y, self:getWidth(), h, 0.35, col[1], col[2], col[3])
    elseif alt then
        self:drawRect(0, y, self:getWidth(), h, 0.10, 1, 1, 1)
    end
    self:drawRect(0, y, 4, h, 0.9, col[1], col[2], col[3])
    self:drawRectBorder(0, y, self:getWidth(), h, 0.25, 0.4, 0.4, 0.4)
    self:drawText(tr(def.name, def.name), 10, y + 4, 1, 1, 1, 1, UIFont.Small)
    local cnt = SF.countNpcApplyListFactions(def.id)
    local sub = string.format(tr("UI_SF_NF_ActiveCount", "%d selected"), cnt)
    self:drawText(sub, 10, y + 20, 0.72, 0.80, 0.88, 0.95, UIFont.Small)
    return y + h
end

function SF_NpcFactionsWindow:drawFactionRow(y, item, alt)
    local f = item.item
    local h = self.itemheight
    if f.enabled then
        self:drawRect(0, y, self:getWidth(), h, 0.24, 0.28, 0.65, 0.42)
    elseif alt then
        self:drawRect(0, y, self:getWidth(), h, 0.10, 1, 1, 1)
    end
    self:drawRectBorder(0, y, self:getWidth(), h, 0.22, 0.4, 0.4, 0.4)

    -- Checkbox box
    local bx, by, bs = 8, y + 7, 14
    self:drawRectBorder(bx, by, bs, bs, 0.9, 0.85, 0.9, 0.95)
    if f.enabled then
        self:drawRect(bx + 3, by + 3, bs - 6, bs - 6, 0.95, 0.45, 0.95, 0.55)
    end

    local label = string.format("[%s] %s", f.kindLabel, f.name)
    self:drawText(label, bx + bs + 8, y + 6, 1, 1, 1, 1, UIFont.Small)
    return y + h
end

function SF_NpcFactionsWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local topY = self:titleBarHeight() + 10
    local leftW = 200
    local btnH = 26
    local listH = self.height - topY - btnH - 36

    self.modListBox = ISScrollingListBox:new(pad, topY + 20, leftW, listH)
    self.modListBox:initialise()
    self.modListBox:instantiate()
    self.modListBox.itemheight = 38
    self.modListBox.selected = 0
    self.modListBox.font = UIFont.Small
    self.modListBox.drawBorder = true
    self.modListBox.doDrawItem = SF_NpcFactionsWindow.drawModRow
    self.modListBox:setOnMouseDownFunction(self, SF_NpcFactionsWindow.onModSelect)
    self:addChild(self.modListBox)

    local rightX = pad + leftW + 12
    local rightW = self.width - rightX - pad
    local descH = 34
    self.factionListBox = ISScrollingListBox:new(rightX, topY + 20 + descH, rightW, listH - descH)
    self.factionListBox:initialise()
    self.factionListBox:instantiate()
    self.factionListBox.itemheight = 28
    self.factionListBox.selected = 0
    self.factionListBox.font = UIFont.Small
    self.factionListBox.drawBorder = true
    self.factionListBox.doDrawItem = SF_NpcFactionsWindow.drawFactionRow
    self.factionListBox:setOnMouseDownFunction(self, SF_NpcFactionsWindow.onFactionClick)
    self:addChild(self.factionListBox)

    local btnY = self.height - btnH - 12
    self.refreshBtn = ISButton:new(rightX, btnY, 100, btnH, tr("UI_SF_NF_Refresh", "Refresh"), self,
        SF_NpcFactionsWindow.onRefreshClick)
    self.refreshBtn:initialise()
    self:addChild(self.refreshBtn)

    self.addCustomBtn = ISButton:new(rightX + 108, btnY, 140, btnH, tr("UI_SF_NF_AddCustom", "Add Faction ID"), self,
        SF_NpcFactionsWindow.onAddCustomClick)
    self.addCustomBtn:initialise()
    self:addChild(self.addCustomBtn)

    self.clearBtn = ISButton:new(rightX + rightW - 96, btnY, 96, btnH, tr("UI_SF_NF_Clear", "Clear List"), self,
        SF_NpcFactionsWindow.onClearClick)
    self.clearBtn:initialise()
    self:addChild(self.clearBtn)
end

function SF_NpcFactionsWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local pad = 12
    local topY = self:titleBarHeight() + 10
    local rightX = pad + 200 + 12

    self:drawText(tr("UI_SF_NF_Mods", "Mod Apply Lists"), pad, topY, 0.92, 0.95, 1.0, 1.0, UIFont.Small)
    self:drawText(tr("UI_SF_NF_Factions", "Loaded NPC Factions (click to toggle)"), rightX, topY,
        0.92, 0.95, 1.0, 1.0, UIFont.Small)

    local activeMod = self:getSelectedList()
    local desc = activeMod and tr(activeMod.description, activeMod.description)
        or tr("UI_SF_NF_NoMods", "No mod apply lists registered.")
    self:drawText(desc, rightX, topY + 22, 0.78, 0.84, 0.92, 0.95, UIFont.Small)
end

function SF_NpcFactionsWindow:close()
    SF_NpcFactionsWindow.openWindows[self.playerNum] = nil
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function SF_NpcFactionsWindow:new(x, y, width, height, character)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.character = character
    o.playerNum = character and character:getPlayerNum() or 0
    o.title = tr("UI_SF_NF_Title", "Style Framework: NPC Faction Apply Lists")
    o.resizable = false
    o.applyLists = {}
    o.factions = {}
    return o
end

function SF.openNpcFactionsUI(character, selectModId)
    local chr = character or (getSpecificPlayer and getSpecificPlayer(0))
    local pNum = chr and chr:getPlayerNum() or 0
    local existing = SF_NpcFactionsWindow.openWindows[pNum]
    if existing then
        existing:close()
    end
    local sw = getCore and getCore():getScreenWidth() or 1280
    local sh = getCore and getCore():getScreenHeight() or 720
    local w, h = 680, 440
    local win = SF_NpcFactionsWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h, chr)
    win:initialise()
    win:addToUIManager()
    win:refresh(selectModId)
    SF_NpcFactionsWindow.openWindows[pNum] = win
    return win
end

return SF
