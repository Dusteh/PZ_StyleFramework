-- Unified Shrine UI + World Interaction (Right-Click Context Menu & Interact Key 'E')
-- Opens a clean modal window for any shrine registered via SF.registerShrine(), supporting:
--   - kind = "item": drag-and-drop item slot + eligible inventory list + timed cast bar
--   - kind = "character": named NPCs & online MP players list + Summon button
--   - kind = "instant": description + Execute button
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "TimedActions/ISBaseTimedAction"
local SF = require "StyleFramework/SF_Shrines"
local Ritual = require "StyleFramework/SF_ShrineRitual"
require "StyleFramework/SF_Glow"

local UI = {}
SF._ShrineUI = UI

-- Player-facing text: the key from Translate/EN/UI.json (UI_SF_Shrine_*), %1.. filled from the arguments, or the
-- English fallback when the game has no such key.
local function tr(key, fallback, ...)
    local text = getTextOrNull and getTextOrNull(key) or fallback or key
    local args = { ... }
    return (text:gsub("%%(%d)", function(n)
        local v = args[tonumber(n)]
        return v ~= nil and tostring(v) or ("%" .. n)
    end))
end
UI.tr = tr

-- Timed Cast Action for Shrine Rituals (e.g. 10-second cast bar) -------------------------------------------------

SFShrineTimedAction = ISBaseTimedAction:derive("SFShrineTimedAction")

function SFShrineTimedAction:isValid()
    return self.character ~= nil and not self.character:isDead()
end

function SFShrineTimedAction:update()
    if self.shrineObj and self.shrineObj.getSquare then
        local sq = self.shrineObj:getSquare()
        if sq then self.character:faceLocation(sq:getX(), sq:getY()) end
    end
    Ritual.progress(self.character, self.action and self:getJobDelta())
end

function SFShrineTimedAction:start()
    self:setActionAnim("Craft")
    Ritual.start(self.character, self.shrineId, self.actionId, self.shrineObj,
        tonumber(self.act and self.act.castSeconds))
end

function SFShrineTimedAction:stop()
    Ritual.stop(self.character, "cancelled")
    ISBaseTimedAction.stop(self)
end

function SFShrineTimedAction:perform()
    local ok, msg = SF.executeShrineAction(self.character, self.shrineId, self.actionId, self.shrineObj, self.payload)
    Ritual.stop(self.character, ok and "done" or "failed")
    if self.onDone then
        pcall(self.onDone, ok, msg)
    elseif self.character and self.character.Say and msg then
        self.character:Say(tostring(msg))
    end
    ISBaseTimedAction.perform(self)
end

function SFShrineTimedAction:new(character, shrineId, actionId, shrineObj, act, payload, onDone)
    local o = ISBaseTimedAction.new(self, character)
    o.shrineId = shrineId
    o.actionId = actionId
    o.shrineObj = shrineObj
    o.act = act
    o.payload = payload
    o.onDone = onDone
    o.stopOnWalk = true
    o.stopOnRun = true
    local secs = tonumber(act and act.castSeconds) or 0
    o.maxTime = math.max(1, math.floor(secs * 30)) -- PZ timed actions run ~30 units/sec
    return o
end

-- Shrine Window --------------------------------------------------------------------------------------------------

SFShrineWindow = ISCollapsableWindow:derive("SFShrineWindow")
SFShrineWindow.instance = nil

local FONT_SMALL = UIFont.Small
local FONT_MED = UIFont.Medium

function SFShrineWindow:initialise()
    ISCollapsableWindow.initialise(self)
end

function SFShrineWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local top = self:titleBarHeight() + 8
    local leftW = 210
    local rightX = pad + leftW + 12
    local rightW = self.width - rightX - pad
    local listH = self.height - top - 44

    -- Left column: Action list
    self.actionList = ISScrollingListBox:new(pad, top, leftW, listH)
    self.actionList:initialise()
    self.actionList:instantiate()
    self.actionList.itemheight = 30
    self.actionList.font = FONT_SMALL
    self.actionList.selected = 1
    self.actionList.backgroundColor = { r = 0.08, g = 0.08, b = 0.1, a = 0.9 }
    self.actionList.borderColor = { r = 0.35, g = 0.35, b = 0.4, a = 1 }
    self.actionList.onmousedown = function(target, item)
        self:selectAction(item)
    end
    self:addChild(self.actionList)

    -- Right column: Picker list (eligible items OR summonable characters)
    self.pickerList = ISScrollingListBox:new(rightX, top + 86, rightW, listH - 134)
    self.pickerList:initialise()
    self.pickerList:instantiate()
    self.pickerList.itemheight = 24
    self.pickerList.font = FONT_SMALL
    self.pickerList.backgroundColor = { r = 0.06, g = 0.06, b = 0.08, a = 0.9 }
    self.pickerList.borderColor = { r = 0.35, g = 0.35, b = 0.4, a = 1 }
    self.pickerList.onmousedown = function(target, item)
        self.selectedPayload = item
    end
    self:addChild(self.pickerList)

    -- Execute button
    self.execBtn = ISButton:new(rightX, self.height - 36, 170, 26, tr("UI_SF_Shrine_Perform", "Perform"), self,
        SFShrineWindow.onExecute)
    self.execBtn:initialise()
    self.execBtn:instantiate()
    self.execBtn.backgroundColor = { r = 0.2, g = 0.35, b = 0.5, a = 0.95 }
    self:addChild(self.execBtn)

    -- Refresh button (for item / target lists)
    self.refreshBtn = ISButton:new(rightX + 180, self.height - 36, 90, 26, tr("UI_SF_Shrine_Refresh", "Refresh"), self,
        SFShrineWindow.refreshPicker)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self:addChild(self.refreshBtn)

    self.statusMsg = ""
    self.statusOk = true
    self:populateActions()
end

-- The shrine's own actions, then Rare rites when rituals are performed here that the player knows
-- (SF_Rituals.lua: a site registered with shrine = this shrine's id); it opens the ritual window.
function UI.ritesAction(player, shrineDef)
    for _, site in ipairs(SF.ritualSitesForShrine and SF.ritualSitesForShrine(shrineDef.id) or {}) do
        if #SF.ritualsForSite(site.id, player) > 0 then
            return { id = "sf:rites", kind = "rites", site = site, name = tr("UI_SF_Shrine_Rites", "Rare rites"),
                description = tr("UI_SF_Shrine_RitesDesc", "Rituals only this place can hold."),
                buttonLabel = tr("UI_SF_Shrine_OpenRites", "Choose a rite") }
        end
    end
    return nil
end

function SFShrineWindow:populateActions()
    self.actionList:clear()
    local actions = {}
    for _, act in ipairs(self.shrineDef.actions or {}) do
        actions[#actions + 1] = act
    end
    actions[#actions + 1] = UI.ritesAction(self.player, self.shrineDef)
    for _, act in ipairs(actions) do
        self.actionList:addItem(act.name or act.id, act)
    end
    if #actions > 0 then
        self.actionList.selected = 1
        self:selectAction(actions[1])
    end
end

function SFShrineWindow:selectAction(act)
    self.currentAction = act
    self.selectedPayload = nil
    self.statusMsg = ""
    self:refreshPicker()
end

-- An item's name for the window: its display name, or its full type.
local function itemLabel(item)
    return (item.getDisplayName and item:getDisplayName()) or item:getFullType()
end

-- Item rows: every inventory item the action accepts.
local function addItemRows(win, act)
    local inv = win.player and win.player:getInventory()
    if inv and inv.getItems then
        local all = inv:getItems()
        for i = 0, all:size() - 1 do
            local item = all:get(i)
            if item and (type(act.accepts) ~= "function" or act.accepts(item, win.player)) then
                win.pickerList:addItem(itemLabel(item), item)
            end
        end
    end
end

-- Character rows: the action's own targets, or everyone SF.listSummonTargets offers.
local function addCharacterRows(win, act)
    local targets = type(act.targets) == "function"
        and act.targets(win.player, win.shrineObj)
        or SF.listSummonTargets(win.player)
    for _, t in ipairs(targets or {}) do
        win.pickerList:addItem(t.label or t.name, t)
    end
end

-- Selects the picker's first row, if any, and makes its item the payload.
local function pickFirst(win)
    if #win.pickerList.items > 0 then
        win.pickerList.selected = 1
        win.selectedPayload = win.pickerList.items[1].item
    end
end

function SFShrineWindow:refreshPicker()
    self.pickerList:clear()
    self.selectedPayload = nil
    local act = self.currentAction
    if not act then return end

    if act.kind == "item" then
        self.pickerList:setVisible(true)
        addItemRows(self, act)
        pickFirst(self)
        self.execBtn:setTitle(act.buttonLabel or tr("UI_SF_Shrine_Channel", "Channel (%1s)", act.castSeconds or 10))
    elseif act.kind == "character" then
        self.pickerList:setVisible(true)
        addCharacterRows(self, act)
        pickFirst(self)
        self.execBtn:setTitle(act.buttonLabel or tr("UI_SF_Shrine_Summon", "Summon"))
    else
        self.pickerList:setVisible(false)
        self.execBtn:setTitle(act.buttonLabel or tr("UI_SF_Shrine_Activate", "Activate"))
    end
end

-- Support dragging an item directly from inventory onto the Shrine window!
function SFShrineWindow:onMouseUp(x, y)
    ISCollapsableWindow.onMouseUp(self, x, y)
    local act = self.currentAction
    if act and act.kind == "item" and ISMouseDrag and ISMouseDrag.dragging then
        local dragged = ISInventoryPane.getActualItems and ISInventoryPane.getActualItems(ISMouseDrag.dragging)
        if dragged and #dragged > 0 then
            local item = dragged[1]
            if type(act.accepts) ~= "function" or act.accepts(item, self.player) then
                self.selectedPayload = item
                local label = (item.getDisplayName and item:getDisplayName()) or item:getFullType()
                self.statusOk = true
                self.statusMsg = tr("UI_SF_Shrine_Selected", "Selected: %1", label)
            else
                self.statusOk = false
                self.statusMsg = tr("UI_SF_Shrine_CannotAccept", "This shrine cannot accept that item for %1.",
                    act.name or act.id)
            end
        end
    end
end

function SFShrineWindow:onExecute()
    local act = self.currentAction
    if not act then return end
    if act.kind == "rites" then
        local player, obj = self.player, self.shrineObj
        self:close()
        SF.openRitualUI(player, obj, act.site)
        return
    end
    if (act.kind == "item" or act.kind == "character") and not self.selectedPayload then
        self.statusOk = false
        self.statusMsg = act.kind == "item"
            and tr("UI_SF_Shrine_PickItem", "Select or drag an eligible item first.")
            or tr("UI_SF_Shrine_PickSurvivor", "Select a survivor from the list first.")
        return
    end

    local onDone = function(ok, msg)
        self.statusOk = ok
        self.statusMsg = tostring(msg or "")
        if self.player and self.player.Say and msg then
            self.player:Say(tostring(msg))
        end
        self:refreshPicker()
    end

    local secs = tonumber(act.castSeconds) or 0
    if secs > 0 and ISTimedActionQueue and ISTimedActionQueue.add then
        self.statusOk = true
        self.statusMsg = tr("UI_SF_Shrine_Channeling", "Channeling (%1s)...", secs)
        ISTimedActionQueue.add(SFShrineTimedAction:new(
            self.player, self.shrineDef.id, act.id, self.shrineObj, act, self.selectedPayload, onDone
        ))
    else
        local ok, msg = SF.executeShrineAction(self.player, self.shrineDef.id, act.id, self.shrineObj,
            self.selectedPayload)
        Ritual.start(self.player, self.shrineDef.id, act.id, self.shrineObj, 0)
        Ritual.stop(self.player, ok and "done" or "failed")
        onDone(ok, msg)
    end
end

-- Simple 2-line wrap: past 54 characters, breaks after the last space within them (or at 54).
local function wrapTwo(desc)
    local line1, line2 = desc, nil
    if #desc > 54 then
        local sp = desc:sub(1, 54):match("^.*()%s") or 54
        line1 = desc:sub(1, sp)
        line2 = desc:sub(sp + 1)
    end
    return line1, line2
end

-- The action's name, description and its kind's prompt, right of the action list.
local function drawAction(win, act, rightX, top)
    local c = win.shrineDef.colour or { 0.8, 0.9, 1.0 }
    win:drawText(act.name or act.id, rightX, top, c[1], c[2], c[3], 1, FONT_MED)
    local line1, line2 = wrapTwo(tostring(act.description or ""))
    win:drawText(line1, rightX, top + 24, 0.85, 0.85, 0.88, 1, FONT_SMALL)
    if line2 then
        win:drawText(line2, rightX, top + 40, 0.85, 0.85, 0.88, 1, FONT_SMALL)
    end
    if act.kind == "item" then
        local selName = win.selectedPayload and itemLabel(win.selectedPayload) or tr("UI_SF_Shrine_DragHint",
            "(drag item here or pick below)")
        win:drawText(tr("UI_SF_Shrine_Item", "Item: %1", selName), rightX, top + 64, 0.95, 0.9, 0.65, 1, FONT_SMALL)
    elseif act.kind == "character" then
        win:drawText(tr("UI_SF_Shrine_PickSummon", "Select survivor to summon:"), rightX, top + 64, 0.9, 0.9,
            0.95, 1, FONT_SMALL)
    end
end

-- The status line at the bottom: green when ok, red when not.
local function drawStatus(win, pad)
    if win.statusMsg and win.statusMsg ~= "" then
        local r, g, b = 0.5, 0.95, 0.6
        if not win.statusOk then r, g, b = 1.0, 0.45, 0.45 end
        win:drawText(win.statusMsg, pad, win.height - 28, r, g, b, 1, FONT_SMALL)
    end
end

function SFShrineWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local pad = 12
    local top = self:titleBarHeight() + 8
    local rightX = pad + 210 + 12
    local act = self.currentAction
    if act then
        drawAction(self, act, rightX, top)
    end
    drawStatus(self, pad)
end

function SFShrineWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if SFShrineWindow.instance == self then
        SFShrineWindow.instance = nil
    end
end

function SFShrineWindow:new(x, y, w, h, player, shrineDef, shrineObj)
    local o = ISCollapsableWindow.new(self, x, y, w, h)
    o.player = player
    o.shrineDef = shrineDef
    o.shrineObj = shrineObj
    o.title = shrineDef.name or tr("UI_SF_Shrine_Shrine", "Shrine")
    o.resizable = false
    o:setWantKeyEvents(true)
    return o
end

function SF.openShrineUI(player, shrineObj, shrineDef)
    player = player or (getSpecificPlayer and getSpecificPlayer(0))
    if not player then return nil end
    shrineDef = shrineDef or SF.getShrineForObject(shrineObj)
    if not shrineDef then return nil end
    if SFShrineWindow.instance then
        SFShrineWindow.instance:close()
    end
    local sw = getCore and getCore():getScreenWidth() or 1280
    local sh = getCore and getCore():getScreenHeight() or 720
    local w, h = 580, 380
    local win = SFShrineWindow:new((sw - w) / 2, (sh - h) / 2, w, h, player, shrineDef, shrineObj)
    win:initialise()
    win:addToUIManager()
    SFShrineWindow.instance = win
    return win
end

-- World Context Menu (Right-Click) & Interact Key ('E') ----------------------------------------------------------

local function onFillWorldObjectContextMenu(playerNum, context, worldobjects)
    local player = getSpecificPlayer and getSpecificPlayer(playerNum)
    if not player or not worldobjects then return end
    for _, obj in ipairs(worldobjects) do
        local def = SF.getShrineForObject(obj)
        if def then
            context:addOption(tr("UI_SF_Shrine_Use", "Use %1", def.name or tr("UI_SF_Shrine_Shrine", "Shrine")),
                player, function(p)
                SF.openShrineUI(p, obj, def)
            end)
            return
        end
    end
end

local function onKeyPressed(key)
    if not getCore then return end
    local interactKey = getCore():getKey("Interact")
    if not interactKey or key ~= interactKey then return end
    local player = getSpecificPlayer and getSpecificPlayer(0)
    if not player or (player.isDead and player:isDead()) then return end
    if SFShrineWindow.instance then return end
    local obj, def = SF.findNearbyShrine(player, 2.2)
    if obj and def then
        -- A ritual site nearer than the shrine has E instead (SF_RitualUI.lua).
        local site, siteD = nil, nil
        if SF.findNearbyRitualSite then
            local _
            site, _, siteD = SF.findNearbyRitualSite(player)
        end
        local square = obj.getSquare and obj:getSquare()
        if site and square and siteD and siteD <= math.sqrt((square:getX() + 0.5 - player:getX()) ^ 2
                + (square:getY() + 0.5 - player:getY()) ^ 2) then
            return
        end
        SF.openShrineUI(player, obj, def)
    end
end

-- Multiplayer Summon Accept/Decline Prompt (prepared for multiplayer, untested in live MP) -----------------------

-- A summon offer's place: x and y numbers, z a number or left out. Anything else moves no one.
local function validPlace(x, y, z)
    return type(x) == "number" and type(y) == "number" and (z == nil or type(z) == "number")
end

-- Moves p beside the summoner at x, y, z.
local function teleportBeside(p, x, y, z)
    local tx, ty, tz = math.floor(x) + 1.5, math.floor(y) + 0.5, math.floor(z or 0)
    if p.teleportTo then
        p:teleportTo(tx, ty, tz)
    else
        p:setX(tx); p:setY(ty); p:setZ(tz)
        if p.setLx then p:setLx(tx); p:setLy(ty); p:setLz(tz) end
    end
end

function UI.promptSummon(fromName, targetPlayer, x, y, z, allowDecline)
    local p = targetPlayer or (getSpecificPlayer and getSpecificPlayer(0))
    if not p or not validPlace(x, y, z) then return end
    local function doTp() teleportBeside(p, x, y, z) end
    if allowDecline == false then
        doTp()
        return
    end
    if ISModalDialog and ISModalDialog.new then
        local sw = getCore and getCore():getScreenWidth() or 1280
        local sh = getCore and getCore():getScreenHeight() or 720
        local modal = ISModalDialog:new((sw - 340) / 2, (sh - 130) / 2, 340, 130,
            tr("UI_SF_Shrine_SummonOffer", "%1 is summoning you to a shrine. Accept?",
                fromName or tr("UI_SF_Shrine_ASurvivor", "A survivor")),
            true, nil, function(_, button)
                if button and button.internal == "YES" then doTp() end
            end)
        modal:initialise()
        modal:addToUIManager()
    else
        doTp()
    end
end

if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(function(module, command, args)
        if module == "StyleFramework" and command == "shrineSummonOffer" and type(args) == "table" then
            UI.promptSummon(args.from, getSpecificPlayer and getSpecificPlayer(0), args.x, args.y, args.z,
                args.allowDecline)
        end
    end)
end

if Events and Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
end
if Events and Events.OnKeyPressed then
    Events.OnKeyPressed.Add(onKeyPressed)
end

return SF
