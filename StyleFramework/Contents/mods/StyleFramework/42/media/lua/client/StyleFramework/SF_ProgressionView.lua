-- The Styles page's progress view: each progression track that concerns the player (points in it, or one of its
-- abilities known), how far to the next slot, and the enhancements its slots take. The active ability's track comes
-- first and open; the others start folded, and a click on a track (or the button, for a controller) folds or opens it.
-- A sub-view of the page (SF_StylePage.lua requires this module and makes one with :new(x, y, page)); loading it
-- defines the class, and says over the player's head when a slot opens.
require "StyleFramework/SF_Abilities"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_Progression"
local SFStyleView = require "StyleFramework/SF_StyleView"
local Common = require "StyleFramework/SF_StylePageCommon"

local FONT_HGT_SMALL, PAD, WIDTH, INDENT = Common.FONT_HGT_SMALL, Common.PAD, Common.WIDTH, Common.INDENT
local ROW_HGT, LIST_HGT, BUTTON_HGT = Common.ROW_HGT, Common.LIST_HGT, Common.BUTTON_HGT
local DETAIL_LINES, COLOR, drawRight = Common.DETAIL_LINES, Common.COLOR, Common.drawRight
local setJoypadRows, moveListSelection, wrapInto = Common.setJoypadRows, Common.moveListSelection, Common.wrapInto
local tr, sameSelection = SFStyleView.tr, SFStyleView.sameSelection

local SFProgressionView = ISPanelJoypad:derive("SFProgressionView")

-- The active ability's tracks, by id.
local function activeTracks(player)
    local ability, active = SF.getActiveAbilityId(player), {}
    for _, id in ipairs(ability and SF.getProgressionTracks() or {}) do
        if (SF.getProgressionTrack(id).abilities or {})[ability] then
            active[id] = true
        end
    end
    return active
end

-- The ids of the tracks that concern a player: the active ability's first, then in the order they were registered.
function SFProgressionView.tracksFor(player)
    local out, rest = {}, {}
    local active = player and activeTracks(player) or {}
    for _, id in ipairs(player and SF.getProgressionTracks() or {}) do
        if active[id] then
            out[#out + 1] = id
        elseif SF.hasProgressionTrack(player, id) then
            rest[#rest + 1] = id
        end
    end
    for _, id in ipairs(rest) do
        out[#out + 1] = id
    end
    return out
end

-- Whether a track's enhancements show: as the player last left it, else only the active ability's do.
function SFProgressionView:isOpen(id)
    local choice = self.folds[id]
    if choice ~= nil then
        return choice
    end
    return self.active[id] == true
end

function SFProgressionView:toggle(id)
    self.folds[id] = not self:isOpen(id)
    self:refresh(true)
end

-- Reads the active ability. A track that has just become its own opens, whatever the player did with it before.
function SFProgressionView:readActive(player)
    local active = activeTracks(player)
    for id in pairs(active) do
        if not self.active[id] then
            self.folds[id] = nil
        end
    end
    self.active = active
end

function SFProgressionView:new(x, y, page)
    local o = ISPanelJoypad.new(self, x, y, WIDTH - PAD * 2, 100)
    o.page = page
    o.background = false
    o.selected = nil
    o.key = nil
    o.folds = {}  -- track id -> true opened, false folded, by the player
    o.active = {} -- track id -> true: the active ability's
    return o
end

function SFProgressionView:createChildren()
    ISPanelJoypad.createChildren(self)
    self.backButton = ISButton:new(0, 0, 90, BUTTON_HGT, getText("UI_SF_Back"), self, SFProgressionView.onBack)
    self.backButton:initialise()
    self:addChild(self.backButton)
    self.list = ISScrollingListBox:new(0, BUTTON_HGT + PAD, self.width, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFProgressionView.drawRow
    self.list:setOnMouseDownFunction(self, SFProgressionView.onClick)
    self:addChild(self.list)
    self.detailY = BUTTON_HGT + PAD + LIST_HGT + PAD
    local row1 = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    self.equipButton = ISButton:new(0, row1, self.width, BUTTON_HGT, getText("UI_SF_Progress_Equip"), self,
        SFProgressionView.onEquip)
    self.equipButton:initialise()
    self:addChild(self.equipButton)
    self.fullHeight = row1 + BUTTON_HGT + PAD
    self:setHeight(self.fullHeight)
end

function SFProgressionView:player()
    return self.page:player()
end

-- What the rows show; they're rebuilt when it changes.
local function rowsKey(player)
    local parts = { tostring(SF.getActiveAbilityId(player)) }
    for _, id in ipairs(SFProgressionView.tracksFor(player)) do
        parts[#parts + 1] = id .. "=" .. SF.getProgression(player, id).points .. ":"
            .. table.concat(SF.getEquippedEnhancements(player, id), "+")
    end
    return table.concat(parts, ",")
end

-- Why an enhancement not equipped can't be yet, or "" when a slot is free for it.
local function slotNote(player, id, progress)
    if SF.getFreeEnhancementSlot(player, id) then
        return ""
    elseif progress.nextThreshold then
        return getText("UI_SF_Progress_SlotAt", tostring(progress.nextThreshold))
    end
    return getText("UI_SF_Progress_SlotsFull")
end

-- The rows of one track: itself, then, when it's open, its enhancements under their heading.
local function trackRows(player, id, open)
    local track, progress = SF.getProgressionTrack(id), SF.getProgression(player, id)
    local enhancements = SF.getEnhancementsFor(id)
    local rows = { { kind = "track", id = id, track = track, progress = progress, text = tr(track.name),
        folds = #enhancements > 0, open = open } }
    if not open or #enhancements == 0 then
        return rows
    end
    rows[2] = { kind = "heading", text = getText("UI_SF_Progress_Enhancements") }
    local note = slotNote(player, id, progress)
    for _, enhId in ipairs(enhancements) do
        local enhancement = SF.getEnhancement(enhId)
        local equipped = SF.hasEnhancement(player, id, enhId)
        rows[#rows + 1] = { kind = "enhancement", id = id .. "/" .. enhId, trackId = id, enhId = enhId,
            enhancement = enhancement, equipped = equipped, note = equipped and "" or note,
            text = tr(enhancement.name) }
    end
    return rows
end

function SFProgressionView:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    self:readActive(player)
    local key = rowsKey(player)
    if not force and key == self.key then
        return
    end
    self.key = key
    local list = self.list
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = -1
    for _, id in ipairs(SFProgressionView.tracksFor(player)) do
        for _, row in ipairs(trackRows(player, id, self:isOpen(id))) do
            row.select = row.id and { kind = row.kind, id = row.id } or nil -- a heading isn't picked
            local item = list:addItem(row.text, row)
            if row.select and sameSelection(row.select, self.selected) then
                list.selected = item.itemindex
            end
        end
    end
    if #list.items == 0 then
        list:addItem(getText("UI_SF_Progress_None"), { kind = "info" })
    elseif list.selected == -1 then
        list.selected = 1
        self.selected = list.items[1].item.select
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

function SFProgressionView:selectedRow()
    local item = self.list.items[self.list.selected]
    return item and item.item or nil
end

function SFProgressionView:updateButtons()
    local row, player = self:selectedRow(), self:player()
    if row and row.kind == "track" and row.folds then
        self.equipButton:setTitle(getText(row.open and "UI_SF_Progress_Fold" or "UI_SF_Progress_Unfold"))
        self.equipButton:setEnable(true)
        return
    end
    local enhancement = row ~= nil and row.kind == "enhancement"
    local equipped = enhancement and row.equipped
    self.equipButton:setTitle(getText(equipped and "UI_SF_Progress_Unequip" or "UI_SF_Progress_Equip"))
    self.equipButton:setEnable(player ~= nil and enhancement
        and (equipped or SF.getFreeEnhancementSlot(player, row.trackId) ~= nil))
end

function SFProgressionView:onSelect(row)
    if row and row.select then
        self.selected = row.select
    end
    self:updateButtons()
end

-- A click on a row: picks it, and folds or opens a track.
function SFProgressionView:onClick(row)
    self:onSelect(row)
    if row and row.kind == "track" and row.folds then
        self:toggle(row.id)
    end
end

-- Takes the selected enhancement out of its slot, or puts it in the track's first free one. On a track, folds or opens
-- it.
function SFProgressionView:onEquip()
    local row, player = self:selectedRow(), self:player()
    if row and row.kind == "track" and row.folds then
        self:toggle(row.id)
        return
    end
    if not row or row.kind ~= "enhancement" or not player then
        return
    end
    local slot = SF.getEnhancementSlot(player, row.trackId, row.enhId)
    if slot then
        SF.unequipEnhancement(player, row.trackId, slot)
    else
        slot = SF.getFreeEnhancementSlot(player, row.trackId)
        if slot then
            SF.equipEnhancement(player, row.trackId, slot, row.enhId)
        end
    end
    self:refresh(true)
end

function SFProgressionView:onBack()
    self.page:setView("main")
end

-- A track's points as the player reads them: "12 / 25", or just the points once every slot is open.
local function pointsText(progress)
    local points = math.floor(progress.points)
    if progress.nextThreshold then
        return getText("UI_SF_Progress_Points", tostring(points), tostring(progress.nextThreshold))
    end
    return tostring(points)
end

-- The bar behind a track's row: how far it is from the last slot's threshold to the next.
local function drawBar(list, y, height, row)
    local progress, thresholds = row.progress, row.track.thresholds
    local from, to = thresholds[progress.unlockedSlots] or 0, progress.nextThreshold
    local share = to and to > from and (progress.points - from) / (to - from) or 1
    local c = row.track.colour or { 0.75, 0.85, 1.0 }
    list:drawRect(0, y, list:getWidth() * math.min(1, math.max(0, share)), height - 1, 0.25, c[1], c[2], c[3])
end

local DRAW = {
    track = function(list, y, item, row, textY)
        drawBar(list, y, item.height, row)
        if row.folds then
            list:drawText(row.open and "-" or "+", 8, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        end
        list:drawText(item.text, INDENT, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        drawRight(list, pointsText(row.progress), textY, COLOR.text)
    end,
    heading = function(list, _, item, _, textY)
        list:drawText(item.text, INDENT * 2, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
    end,
    -- Green when equipped, white when a slot is free for it, else greyed with when one opens.
    enhancement = function(list, _, item, row, textY)
        local c = row.equipped and COLOR.active or row.note == "" and COLOR.text or COLOR.disabled
        list:drawText(item.text, INDENT * 3, textY, c.r, c.g, c.b, 1, UIFont.Small)
        if row.equipped then
            drawRight(list, getText("UI_SF_Progress_Equipped"), textY, COLOR.active)
        elseif row.note ~= "" then
            drawRight(list, row.note, textY, COLOR.dim)
        end
    end,
    info = function(list, _, item, _, textY)
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
    end,
}

function SFProgressionView.drawRow(list, y, item)
    local row = item.item
    if list.selected == item.index and row.select then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    end
    DRAW[row.kind](list, y, item, row, y + (item.height - FONT_HGT_SMALL) / 2)
    return y + item.height
end

-- What the selected row means: a track's slots, or what an enhancement does.
local function detailOf(row)
    if row.kind == "track" then
        return tr(row.track.description), getText("UI_SF_Progress_Slots", tostring(row.progress.unlockedSlots),
            tostring(row.progress.maxSlots))
    elseif row.kind == "enhancement" then
        return tr(row.enhancement.description), row.note
    end
    return "", ""
end

function SFProgressionView:detailLines()
    local row = self:selectedRow()
    local description, state = "", ""
    if row then
        description, state = detailOf(row)
    end
    local lines = description ~= "" and wrapInto(description, COLOR.text, {}, self.width) or {}
    while #lines >= DETAIL_LINES do
        lines[#lines] = nil
    end
    if state ~= "" then
        lines[#lines + 1] = { text = state, color = COLOR.dim }
    end
    return lines
end

function SFProgressionView:render()
    ISPanelJoypad.render(self)
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, 0, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
    end
end

function SFProgressionView:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    setJoypadRows(self, { { self.equipButton }, { self.backButton } })
    if self.equipButton.setJoypadFocused then
        self.equipButton:setJoypadFocused(true, joypadData)
    end
end

local function selectable(row)
    return row.select ~= nil
end

function SFProgressionView:onJoypadDirUp()
    moveListSelection(self.list, -1, selectable, function(row) self:onSelect(row) end)
end

function SFProgressionView:onJoypadDirDown()
    moveListSelection(self.list, 1, selectable, function(row) self:onSelect(row) end)
end

function SFProgressionView:onJoypadDown(button, joypadData)
    if Joypad and button == Joypad.BButton then
        self:onBack()
        return
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

-- Says over a local player's head when their new points open a slot.
function SFProgressionView.announce(character, trackId, oldPoints, newPoints)
    if not oldPoints or not newPoints or newPoints <= oldPoints or not character:isLocalPlayer() then
        return
    end
    local track = SF.getProgressionTrack(trackId)
    for _, threshold in ipairs(track.thresholds) do
        if oldPoints < threshold and newPoints >= threshold then
            if SF.trace then
                print("[StyleFramework] progress_slot_opened track=" .. trackId .. " threshold=" .. threshold)
            end
            if HaloTextHelper then
                HaloTextHelper.addGoodText(character, getText("UI_SF_Progress_SlotOpened", tr(track.name)))
            end
        end
    end
end

SF.onProgressionChanged(SFProgressionView.announce)

return SFProgressionView
