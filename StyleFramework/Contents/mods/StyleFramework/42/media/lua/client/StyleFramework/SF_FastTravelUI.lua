-- Reusable Fast Travel UI for Style Framework:
--   Left pane: saved locations list + CRUD controls (Save Here, Rename, Delete) + Travel button.
--   Right pane: embedded B42 UIWorldMap preview centered on the selected destination with waypoint pins.
--
--   local SF = require "StyleFramework/SF_FastTravel"
--   SF.openFastTravelUI(playerObj, "awakened_recall")
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISTextBox"
require "ISUI/Maps/ISMapDefinitions"

local SF = require "StyleFramework/SF_FastTravel"

local function tr(key, fallback)
    if getTextOrNull then
        local v = getTextOrNull(key)
        if v then return v end
    elseif getText then
        return getText(key)
    end
    return fallback or key
end

-- Embedded B42 WorldMap preview panel ----------------------------------------------------------------------------

local SF_FastTravelMap = ISPanel:derive("SF_FastTravelMap")

function SF_FastTravelMap:instantiate()
    if UIWorldMap and UIWorldMap.new then
        self.javaObject = UIWorldMap.new(self)
        self.mapAPI = self.javaObject:getAPIv3()
        if MapItem and MapItem.getSingleton then
            self.mapAPI:setMapItem(MapItem.getSingleton())
        end
        self.mapAPI:setMaxZoom(20)
        self.javaObject:setX(self.x)
        self.javaObject:setY(self.y)
        self.javaObject:setWidth(self.width)
        self.javaObject:setHeight(self.height)
        self.javaObject:setAnchorLeft(self.anchorLeft)
        self.javaObject:setAnchorRight(self.anchorRight)
        self.javaObject:setAnchorTop(self.anchorTop)
        self.javaObject:setAnchorBottom(self.anchorBottom)
        self:initMapData()
        self:createChildren()
    else
        ISPanel.instantiate(self)
    end
end

function SF_FastTravelMap:initMapData()
    if not self.mapAPI then return end
    if getLotDirectories then
        local dirs = getLotDirectories()
        if dirs then
            for i = 1, dirs:size() do
                local dir = dirs:get(i - 1)
                local file = "media/maps/" .. dir .. "/worldmap.xml"
                if fileExists and fileExists(file) then
                    self.mapAPI:addData(file)
                end
                self.mapAPI:endDirectoryData()
                self.mapAPI:addImages("media/maps/" .. dir)
            end
        end
    end
    self.mapAPI:setBoundsFromWorld()
    self.mapAPI:setZoom(17.5)
    self.mapAPI:setBoolean("HideUnvisited", true)
    self.mapAPI:setBoolean("Players", true)
    self.mapAPI:setBoolean("Symbols", false)
    self.mapAPI:setBoolean("MiniMapSymbols", true)
    self.mapAPI:setBoolean("ImagePyramid", false)
    if MapUtils and MapUtils.initDefaultStyleV1 then
        MapUtils.initDefaultStyleV1(self)
    end
end

function SF_FastTravelMap:centerOn(x, y, zoom)
    if not self.mapAPI or not x or not y then return end
    self.mapAPI:centerOn(x, y)
    if zoom then
        self.mapAPI:setZoom(zoom)
    end
end

function SF_FastTravelMap:onMouseDown(x, y)
    if not self.mapAPI then return false end
    self.dragging = true
    self.dragStartX = x
    self.dragStartY = y
    self.dragStartCX = self.mapAPI:getCenterWorldX()
    self.dragStartCY = self.mapAPI:getCenterWorldY()
    self.dragStartWorldX = self.mapAPI:uiToWorldX(x, y)
    self.dragStartWorldY = self.mapAPI:uiToWorldY(x, y)
    return true
end

function SF_FastTravelMap:onMouseUp()
    self.dragging = false
    return true
end

function SF_FastTravelMap:onMouseUpOutside()
    self.dragging = false
end

function SF_FastTravelMap:onMouseMove()
    if self.dragging and self.mapAPI then
        local mx, my = self:getMouseX(), self:getMouseY()
        local wx = self.mapAPI:uiToWorldX(mx, my)
        local wy = self.mapAPI:uiToWorldY(mx, my)
        self.mapAPI:centerOn(
            self.dragStartCX - (wx - self.dragStartWorldX),
            self.dragStartCY - (wy - self.dragStartWorldY)
        )
    end
end

function SF_FastTravelMap:onMouseWheel(del)
    if self.mapAPI then
        self.mapAPI:zoomAt(self:getMouseX(), self:getMouseY(), del)
        return true
    end
    return false
end

function SF_FastTravelMap:render()
    ISPanel.render(self)
    if not self.mapAPI or not self.parentWindow then return end

    local anchors = self.parentWindow.anchors or {}
    local selected = self.parentWindow:getSelectedAnchor()
    local col = self.parentWindow.colour or { 0.55, 0.75, 1.0 }

    -- Draw all saved anchors as pins; highlight the selected destination brightly.
    for _, a in ipairs(anchors) do
        local isSel = selected and selected.id == a.id
        local ux = self.mapAPI:worldToUIX(a.x, a.y)
        local uy = self.mapAPI:worldToUIY(a.x, a.y)
        if ux >= 4 and ux <= self.width - 4 and uy >= 4 and uy <= self.height - 4 then
            if isSel then
                self:drawRect(ux - 10, uy - 1, 20, 2, 0.9, col[1], col[2], col[3])
                self:drawRect(ux - 1, uy - 10, 2, 20, 0.9, col[1], col[2], col[3])
                self:drawRect(ux - 5, uy - 5, 10, 10, 0.95, col[1], col[2], col[3])
                self:drawRectBorder(ux - 6, uy - 6, 12, 12, 1.0, 1.0, 1.0, 1.0)
                self:drawTextCentre(a.name, ux, uy + 10, 1.0, 1.0, 1.0, 1.0, UIFont.Small)
            else
                self:drawRect(ux - 3, uy - 3, 6, 6, 0.85, col[1], col[2], col[3])
                self:drawRectBorder(ux - 4, uy - 4, 8, 8, 0.8, 0.1, 0.1, 0.1)
            end
        end
    end

    self:drawRectBorder(0, 0, self.width, self.height, 0.7, 0.4, 0.4, 0.4)
end

function SF_FastTravelMap:new(x, y, width, height, parentWindow)
    local o = ISPanel:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.parentWindow = parentWindow
    o.backgroundColor = { r = 0.08, g = 0.09, b = 0.11, a = 1.0 }
    return o
end

-- Main Fast Travel Window ----------------------------------------------------------------------------------------

SF_FastTravelWindow = ISCollapsableWindow:derive("SF_FastTravelWindow")
SF_FastTravelWindow.openWindows = SF_FastTravelWindow.openWindows or {}

function SF_FastTravelWindow:getSelectedAnchor()
    if not self.listBox or not self.listBox.items then return nil end
    local idx = self.listBox.selected
    local row = idx and self.listBox.items[idx]
    return row and row.item or nil
end

function SF_FastTravelWindow:refresh(selectId)
    self.anchors = SF.getTravelAnchors(self.character, self.providerId)
    self.maxAnchors = SF.getMaxTravelAnchors(self.character, self.providerId)

    self.listBox:clear()
    local targetIdx = 1
    for i, a in ipairs(self.anchors) do
        self.listBox:addItem(a.name, a)
        if selectId and a.id == selectId then
            targetIdx = i
        end
    end
    if #self.anchors > 0 then
        self.listBox.selected = math.min(targetIdx, #self.anchors)
    else
        self.listBox.selected = 0
    end

    self:updateSelectionState()
end

function SF_FastTravelWindow:updateSelectionState()
    local sel = self:getSelectedAnchor()
    local atLimit = #self.anchors >= self.maxAnchors
    local cd = SF.getFastTravelCooldown(self.character, self.providerId)

    self.saveBtn:setEnable(not atLimit)
    self.saveBtn.tooltip = atLimit and tr("UI_SF_FT_LimitReached", "Saved location limit reached.") or nil

    self.renameBtn:setEnable(sel ~= nil)
    self.deleteBtn:setEnable(sel ~= nil)

    local canGo = sel ~= nil and cd <= 0 and not SF.isFastTraveling(self.character)
    self.travelBtn:setEnable(canGo)
    if cd > 0 then
        self.travelBtn.tooltip = string.format(tr("UI_SF_FT_Cooldown", "Cooldown: %.0fs"), math.ceil(cd))
    else
        self.travelBtn.tooltip = nil
    end

    if self.mapPanel then
        if sel then
            self.mapPanel:centerOn(sel.x, sel.y, 17.5)
        elseif self.character then
            self.mapPanel:centerOn(self.character:getX(), self.character:getY(), 17.5)
        end
    end
end

function SF_FastTravelWindow:onListMouseDown(item)
    self:updateSelectionState()
end

function SF_FastTravelWindow:onSaveClick()
    local defaultName = "Location " .. tostring(#self.anchors + 1)
    local modal = ISTextBox:new(
        self:getX() + 80, self:getY() + 120, 320, 140,
        tr("UI_SF_FT_SavePrompt", "Name this location:"),
        defaultName,
        self,
        self.onSaveConfirm,
        self.playerNum
    )
    modal:initialise()
    modal:addToUIManager()
end

function SF_FastTravelWindow:onSaveConfirm(button)
    if button.internal ~= "OK" then return end
    local text = button.parent.entry:getText()
    local saved = SF.saveTravelAnchor(self.character, self.providerId, text)
    if saved then
        self:refresh(saved.id)
    end
end

function SF_FastTravelWindow:onRenameClick()
    local sel = self:getSelectedAnchor()
    if not sel then return end
    local modal = ISTextBox:new(
        self:getX() + 80, self:getY() + 120, 320, 140,
        tr("UI_SF_FT_RenamePrompt", "Rename location:"),
        sel.name,
        self,
        self.onRenameConfirm,
        self.playerNum,
        sel.id
    )
    modal:initialise()
    modal:addToUIManager()
end

function SF_FastTravelWindow:onRenameConfirm(button, anchorId)
    if button.internal ~= "OK" then return end
    local text = button.parent.entry:getText()
    local updated = SF.updateTravelAnchor(self.character, self.providerId, anchorId, { name = text })
    if updated then
        self:refresh(updated.id)
    end
end

function SF_FastTravelWindow:onDeleteClick()
    local sel = self:getSelectedAnchor()
    if not sel then return end
    SF.removeTravelAnchor(self.character, self.providerId, sel.id)
    self:refresh(nil)
end

function SF_FastTravelWindow:onTravelClick()
    local sel = self:getSelectedAnchor()
    if not sel then return end
    local ok = SF.startFastTravel(self.character, self.providerId, sel.id)
    if ok then
        self:close()
    end
end

function SF_FastTravelWindow:drawListRow(y, item, alt)
    local a = item.item
    local h = self.itemheight
    if self.selected == item.index then
        self:drawRect(0, y, self:getWidth(), h, 0.35, 0.45, 0.65, 0.95)
    elseif alt then
        self:drawRect(0, y, self:getWidth(), h, 0.12, 1, 1, 1)
    end
    self:drawRectBorder(0, y, self:getWidth(), h, 0.25, 0.4, 0.4, 0.4)
    self:drawText(a.name, 8, y + 4, 1, 1, 1, 1, UIFont.Small)
    local coords = string.format("%d, %d (Z:%d)", math.floor(a.x), math.floor(a.y), math.floor(a.z or 0))
    self:drawText(coords, 8, y + 20, 0.72, 0.78, 0.85, 0.9, UIFont.Small)
    return y + h
end

function SF_FastTravelWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local topY = self:titleBarHeight() + 8
    local leftW = 240
    local btnH = 26
    local footerH = 24
    local listH = self.height - topY - (btnH * 2 + 24) - footerH - 22

    self.listBox = ISScrollingListBox:new(pad, topY + 22, leftW, math.max(80, listH))
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox.itemheight = 38
    self.listBox.selected = 0
    self.listBox.joypadParent = self
    self.listBox.font = UIFont.Small
    self.listBox.drawBorder = true
    self.listBox.doDrawItem = SF_FastTravelWindow.drawListRow
    self.listBox:setOnMouseDownFunction(self, SF_FastTravelWindow.onListMouseDown)
    self:addChild(self.listBox)

    local row1Y = self.listBox:getBottom() + 8
    local halfW = math.floor((leftW - 6) / 2)
    self.saveBtn = ISButton:new(pad, row1Y, halfW, btnH, tr("UI_SF_FT_SaveHere", "Save Here"), self,
        SF_FastTravelWindow.onSaveClick)
    self.saveBtn:initialise()
    self:addChild(self.saveBtn)

    self.renameBtn = ISButton:new(pad + halfW + 6, row1Y, leftW - halfW - 6, btnH, tr("UI_SF_FT_Rename", "Rename"),
        self, SF_FastTravelWindow.onRenameClick)
    self.renameBtn:initialise()
    self:addChild(self.renameBtn)

    local row2Y = row1Y + btnH + 6
    self.deleteBtn = ISButton:new(pad, row2Y, halfW, btnH, tr("UI_SF_FT_Delete", "Delete"), self,
        SF_FastTravelWindow.onDeleteClick)
    self.deleteBtn:initialise()
    self:addChild(self.deleteBtn)

    self.travelBtn = ISButton:new(pad + halfW + 6, row2Y, leftW - halfW - 6, btnH, tr("UI_SF_FT_Travel", "Travel"),
        self, SF_FastTravelWindow.onTravelClick)
    self.travelBtn:initialise()
    self.travelBtn.backgroundColor = { r = 0.18, g = 0.36, b = 0.52, a = 0.95 }
    self.travelBtn.backgroundColorMouseOver = { r = 0.25, g = 0.48, b = 0.68, a = 1.0 }
    self:addChild(self.travelBtn)

    -- Right pane: live world map preview
    local mapX = pad + leftW + 12
    local mapW = self.width - mapX - pad
    local mapH = self.height - topY - footerH - 12
    self.mapPanel = SF_FastTravelMap:new(mapX, topY, mapW, mapH, self)
    self.mapPanel:initialise()
    self.mapPanel:instantiate()
    self:addChild(self.mapPanel)
end

function SF_FastTravelWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local topY = self:titleBarHeight() + 10
    local header = string.format("%s (%d / %d)", tr("UI_SF_FT_Locations", "Saved Locations"), #self.anchors,
        self.maxAnchors)
    self:drawText(header, 12, topY, 0.92, 0.95, 1.0, 1.0, UIFont.Small)

    local def = SF.getFastTravel(self.providerId)
    local castSec = def
        and (type(def.castSeconds) == "function" and def.castSeconds(self.character) or def.castSeconds)
        or 3.0
    local footer = string.format(
        tr("UI_SF_FT_CostSummary", "Cast: %.1fs  •  Drains all stamina & causes tiredness"),
        tonumber(castSec) or 3.0)
    self:drawText(footer, 12, self.height - 22, 0.78, 0.82, 0.88, 0.95, UIFont.Small)
end

function SF_FastTravelWindow:close()
    SF_FastTravelWindow.openWindows[self.playerNum] = nil
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function SF_FastTravelWindow:new(x, y, width, height, character, providerId)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.character = character
    o.playerNum = character and character:getPlayerNum() or 0
    o.providerId = providerId
    local def = SF.getFastTravel(providerId)
    o.colour = (def and def.colour) or { 0.55, 0.75, 1.0 }
    o.title = tr(def and def.name or "UI_SF_FT_Title", "Fast Travel")
    o.resizable = false
    o.anchors = {}
    o.maxAnchors = SF.getMaxTravelAnchors(character, providerId)
    return o
end

--- Open (or toggle/focus) the Fast Travel window for a player and registered provider.
function SF.openFastTravelUI(character, providerId)
    if not character or not SF.getFastTravel(providerId) then return nil end
    local pNum = character:getPlayerNum()
    local existing = SF_FastTravelWindow.openWindows[pNum]
    if existing then
        existing:close()
    end

    local sw = getCore and getCore():getScreenWidth() or 1280
    local sh = getCore and getCore():getScreenHeight() or 720
    local w, h = 660, 420
    local win = SF_FastTravelWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h, character, providerId)
    win:initialise()
    win:addToUIManager()
    win:refresh(nil)
    SF_FastTravelWindow.openWindows[pNum] = win
    return win
end

return SF
