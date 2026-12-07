-- The chain editor: builds the player's chain (SF_Moves.lua), opened from the Styles page. The same window picks an
-- item's guard or rest pose (one slot, the poses of that kind).
--
--   Your chain                                 +-----------+
--   > Swing 1: Side swing (Two-handed)  Both   |           |
--     Swing 2: Overhead (One-handed)    Main   |  preview  |
--     Swing 3: cut1 (Photon Sword)      Both   |  (3D, the |
--     Swing 4: Spear lunge (Spear)      Both   |  move, in |
--   [Add swing]  [Remove swing]   4 of 8 moves  |  hand)    |
--   +--------------------------------+         |           |
--   | One-handed                     |         |           |
--   |   Side swing          Main hand|         +-----------+
--   |   ...                          |         Overhead
--   +--------------------------------+
--   [Save]  [Default]  [Cancel]
--   [Saved chains v]  [Update]  [Save as...]  [Rename...]  [Delete]    (the chain only, not a pose)
--
-- Click a swing, then a move: the move goes in that swing and the next swing is selected. Each move shows its grip:
-- the hands the weapon moves to before that swing (SF_Grip.lua). The preview (SF_MovePreview.lua) plays the move just
-- picked, or the move of the swing clicked, holding what the player holds; one without a clip isn't previewed. Save
-- keeps the chain (for every weapon), Default fills the four swings with the held item's own (SF.defaultChain: its
-- style's combo, else the game's swings for its kind), to save or change first, Cancel changes nothing. Picking a
-- guard, rest or sneak pose, Default forgets the pick. The saved chains row keeps named chains of the player's own
-- (SF.saveChain): picking one makes it the chain in use at once (SF.useSavedChain) and puts it in the swings;
-- Update keeps the swings as they are under the picked name (and in use); Save as... names them, and uses them;
-- Rename... and Delete (asked first). One editor at a time.
--
-- Like the page it reads and writes only through the public API (SF.chainMoves, SF.getChain, SF.getCombo,
-- The swings show SLOT_ROWS at a time; the mouse wheel over them scrolls, and the selected swing is kept in view. Add
-- swing puts a copy of the selected swing after it, up to SF.maxChainLength() (the Moves per Chain sandbox option);
-- Remove swing takes the selected one out, down to one.
--
-- SF.setChain; SF.getGuardPoses, SF.getGuardPose, SF.setGuardPose, and the same for rest poses).
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISTextBox"
require "ISUI/ISModalDialog"
local SF = require "StyleFramework/SF_Moves"
local SFMovePreview = require "StyleFramework/SF_MovePreview"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local LIST_W = 400
local PREVIEW_W = 200
local WIDTH = PAD * 3 + LIST_W + PREVIEW_W
local ROW_HGT = FONT_HGT_SMALL + 6
local LIST_ROWS = 12
local BUTTON_HGT = FONT_HGT_SMALL + 8
local INDENT = 16
local SLOT_ROWS = 6 -- swings shown at once

local COLOR = {
    title = { r = 0.95, g = 0.9, b = 0.6 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    group = { r = 0.85, g = 0.8, b = 0.55 },
    inChain = { r = 0.45, g = 0.9, b = 0.45 },
}

local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

-- "Both hands", "Main hand", or "" for a move that keeps the grip.
local function gripLabel(grip)
    local slot = grip and SF.GRIPS[grip]
    return slot and getText("UI_SF_Slot_" .. slot) or ""
end

local SFChainEditor = ISPanelJoypad:derive("SFChainEditor")
SFChainEditor.instance = nil

-- What the chain starts as: the player's chain (its first moves, past the limit), else the combo in use now,
-- repeated to a new chain's length.
local function startingChain(player)
    local chain = SF.getChain(player)
    if chain then
        while #chain > SF.maxChainLength() do
            table.remove(chain)
        end
        return chain
    end
    chain = {}
    local steps = SF.getCombo(player)
    if steps and #steps > 0 then
        for i = 1, SF.newChainLength() do
            chain[i] = steps[(i - 1) % #steps + 1].ref
        end
    else
        -- Nothing swings a chain now: the held item's own (the game's swings for its kind), else the first move.
        local default = SF.defaultChain(player, player:getPrimaryHandItem())
        if default then
            return default
        end
        local first = SF.getMoves()[1]
        for i = 1, SF.newChainLength() do
            chain[i] = first and first.id or nil
        end
    end
    return chain
end

-- options: { mode = "chain" } or { mode = "guard" | "rest" | "sneak", item = full type, itemName = shown name }.
-- a pose mode and its name in the API and text keys
local POSE_MODES = { guard = "Guard", rest = "Rest", sneak = "Sneak", aim = "Aim" }
function SFChainEditor:new(x, y, playerNum, options, onDone)
    local slots = POSE_MODES[options.mode] and 1 or math.min(SLOT_ROWS, SF.maxChainLength())
    local height = PAD * 6 + FONT_HGT_SMALL * 2 + BUTTON_HGT * (slots + 1) + ROW_HGT * LIST_ROWS
    if not POSE_MODES[options.mode] then
        height = height + (BUTTON_HGT + PAD) * 2 -- the add/remove row, and the saved chains row
    end
    local o = ISPanelJoypad.new(self, x, y, WIDTH, height)
    o.playerNum = playerNum
    o.mode = options.mode
    o.pose = POSE_MODES[options.mode] -- "Guard", "Rest", or nil for the chain
    o.technique = options.mode == "technique" and options.ability or nil -- the ability whose chain this edits
    o.itemKey = options.item
    o.itemName = options.itemName
    o.slotCount = slots -- swing buttons shown
    o.onDone = onDone
    o.slot = 1 -- the selected swing, in the chain
    o.top = 1 -- the swing the first button shows
    o.moveWithMouse = true
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.6, g = 0.6, b = 0.6, a = 1 }
    return o
end

function SFChainEditor:player()
    local player = getSpecificPlayer(self.playerNum)
    if player and not player:isDead() then
        return player
    end
    return nil
end

-- The entry's label: its name and the group it's from.
function SFChainEditor:label(id)
    local entry = self.byId[id]
    if not entry then
        return id and tostring(id) or getText("UI_SF_GuardNone")
    end
    local group = tr(entry.group)
    return group ~= "" and (tr(entry.name) .. " (" .. group .. ")") or tr(entry.name)
end

-- The entries the list offers, each { id, name, group, clip, grip }.
function SFChainEditor:entries(player)
    local list = {}
    if self.pose then
        for _, pose in ipairs(SF["get" .. self.pose .. "Poses"]()) do
            list[#list + 1] = { id = pose.id, name = pose.name, group = pose.group, clip = pose.clip,
                grip = pose.grip }
        end
        return list
    end
    for _, step in ipairs(SF.chainMoves(player)) do
        list[#list + 1] = { id = step.ref, name = step.name, group = step.group, clip = step.clip, grip = step.grip }
    end
    return list
end

-- The moves (or poses) offered, by id too, and the chain the swings start from.
local function loadEntries(editor, player)
    editor.moves = editor:entries(player)
    editor.byId = {}
    for _, entry in ipairs(editor.moves) do
        editor.byId[entry.id] = entry
    end
    if editor.pose then
        local pose = player and SF["get" .. editor.pose .. "Pose"](player, editor.itemKey)
        editor.chain = { pose and pose.id or nil }
    elseif editor.technique then
        editor.chain = player and SF.getTechniqueChain(player, editor.technique) or {}
    else
        editor.chain = player and startingChain(player) or {}
    end
end

-- The swing buttons, from y down; returns the y below them.
local function createSlotButtons(editor, y)
    local top = y
    editor.slotButtons = {}
    for i = 1, editor.slotCount do
        local b = ISButton:new(PAD, y, LIST_W, BUTTON_HGT, "", editor, SFChainEditor.onSlot)
        b:initialise()
        b:instantiate()
        b.internal = i
        editor:addChild(b)
        editor.slotButtons[i] = b
        y = y + BUTTON_HGT
    end
    editor.slotsTop, editor.slotsBottom = top, y
    return y
end

local THIRD_W = math.floor((LIST_W - PAD * 2) / 3) -- a button a third of the list wide, with a PAD between

-- A button with a tooltip, at box { x, y, width }.
local function toolButton(editor, box, title, tooltip, onclick)
    local b = ISButton:new(box[1], box[2], box[3], BUTTON_HGT, title, editor, onclick)
    b:initialise()
    b:instantiate()
    b:setTooltip(tooltip)
    editor:addChild(b)
    return b
end

-- Add swing and Remove swing at y, and where the count goes beside them; returns the y below them.
local function createSwingRow(editor, y)
    local w = THIRD_W
    editor.addButton = toolButton(editor, { PAD, y, w }, getText("UI_SF_ChainAdd"), getText("UI_SF_ChainAdd_tooltip"),
        SFChainEditor.onAddSwing)
    editor.removeButton = toolButton(editor, { PAD * 2 + w, y, w }, getText("UI_SF_ChainRemove"),
        getText("UI_SF_ChainRemove_tooltip"), SFChainEditor.onRemoveSwing)
    editor.countX, editor.countY = PAD * 3 + w * 2, y + (BUTTON_HGT - FONT_HGT_SMALL) / 2
    return y + BUTTON_HGT + PAD
end

-- The list of moves at y, under a heading for each group.
local function createList(editor, y)
    local list = ISScrollingListBox:new(PAD, y, LIST_W, ROW_HGT * LIST_ROWS)
    editor.list = list
    list:initialise()
    list:instantiate()
    list.itemheight = ROW_HGT
    list.font = UIFont.Small
    list.drawBorder = true
    list.doDrawItem = SFChainEditor.drawRow
    list.editor = editor
    list:setOnMouseDownFunction(editor, SFChainEditor.onPick)
    editor:addChild(list)
    local group
    for _, entry in ipairs(editor.moves) do
        local heading = tr(entry.group)
        if heading ~= group then
            group = heading
            list:addItem(heading ~= "" and heading or getText("UI_SF_MoveGroup_Other"), { heading = true })
        end
        list:addItem(tr(entry.name), { move = entry })
    end
end

-- The preview, beside the swings and the list (top to y, less a PAD), as tall as both; its caption at y.
local function createPreview(editor, player, top, y)
    editor.preview = SFMovePreview:new(PAD * 2 + LIST_W, top, PREVIEW_W, y - PAD - top)
    editor.preview:initialise()
    editor:addChild(editor.preview)
    editor.preview:setup(player)
    editor.previewY = y
    editor:showMove(editor.chain[1])
end

-- Save, Default and Cancel at y (their tooltips the pose's in a pose mode), and the saved chains row below.
local function createBottomRow(editor, y)
    local function at(i)
        return { PAD + (THIRD_W + PAD) * (i - 1), y, THIRD_W }
    end
    local pose = editor.pose
    editor.saveButton = toolButton(editor, at(1), getText("UI_SF_ChainSave"),
        getText(pose and ("UI_SF_" .. pose .. "Save_tooltip") or "UI_SF_ChainSave_tooltip"), SFChainEditor.onSave)
    editor.ownButton = toolButton(editor, at(2), getText("UI_SF_ChainOwn"),
        getText(pose and ("UI_SF_" .. pose .. "Default_tooltip") or "UI_SF_ChainOwn_tooltip"), SFChainEditor.onOwn)
    editor.cancelButton = toolButton(editor, at(3), getText("UI_SF_ChainCancel"), getText("UI_SF_ChainCancel_tooltip"),
        SFChainEditor.onCancel)
    if not pose then
        editor:createSavedRow(y + BUTTON_HGT + PAD)
    end
end

function SFChainEditor:createChildren()
    ISPanelJoypad.createChildren(self)
    local player = self:player()
    loadEntries(self, player)
    local top = PAD + FONT_HGT_SMALL * 2 + PAD
    local y = createSlotButtons(self, top) + PAD
    if not self.pose then
        y = createSwingRow(self, y)
    end
    createList(self, y)
    y = y + ROW_HGT * LIST_ROWS + PAD
    createPreview(self, player, top, y)
    createBottomRow(self, y)
    self:updateSlots()
end

-- Saved chains: a list of the player's named chains (SF.getSavedChains), the one in use picked (SF.getChainName).
-- Picking one uses it. Update (the swings as they are, under the picked name), Save as... (under a new name, then
-- used), Rename... and Delete (asked first). A chain in use that isn't saved shows as the list's first entry.
local SAVED_COMBO_W = 200

function SFChainEditor:createSavedRow(y)
    self.savedCombo = ISComboBox:new(PAD, y, SAVED_COMBO_W, BUTTON_HGT, self, SFChainEditor.onSavedPicked)
    self.savedCombo:initialise()
    self:addChild(self.savedCombo)
    local x = PAD * 2 + SAVED_COMBO_W
    local w = math.floor((WIDTH - x - PAD - PAD * 3) / 4)
    local function button(i, key, onclick)
        local b = ISButton:new(x + (w + PAD) * (i - 1), y, w, BUTTON_HGT, getText(key), self, onclick)
        b:initialise()
        b:instantiate()
        b:setTooltip(getText(key .. "_tooltip"))
        self:addChild(b)
        return b
    end
    self.updateButton = button(1, "UI_SF_SavedUpdate", SFChainEditor.onSavedUpdate)
    self.saveAsButton = button(2, "UI_SF_SavedSaveAs", SFChainEditor.onSavedSaveAs)
    self.renameButton = button(3, "UI_SF_SavedRename", SFChainEditor.onSavedRename)
    self.deleteButton = button(4, "UI_SF_SavedDelete", SFChainEditor.onSavedDelete)
    self:refreshSaved(self:currentSavedName(self:player()))
end

local function sameRefs(a, b)
    if not a or not b or #a ~= #b then
        return false
    end
    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end
    return true
end

-- The saved chain name currently in use (for primary chain: SF.getChainName; for a technique: matching saved chain).
function SFChainEditor:currentSavedName(player)
    if not player then
        return nil
    end
    if not self.technique then
        return SF.getChainName(player)
    end
    local saved = SF.getSavedChains(player) or {}
    if self.techniqueSavedName then
        for _, entry in ipairs(saved) do
            if entry.name == self.techniqueSavedName then
                return entry.name
            end
        end
    end
    for _, entry in ipairs(saved) do
        if sameRefs(entry.moves, self.chain) then
            self.techniqueSavedName = entry.name
            return entry.name
        end
    end
    return nil
end

-- The name picked in the list, or nil (none saved, or the unsaved entry picked).
function SFChainEditor:savedName()
    if not self.savedCombo or not self.savedHas then
        return nil
    end
    if self.savedPlaceholder and self.savedCombo.selected == 1 then
        return nil
    end
    return self.savedCombo:getSelectedText()
end

-- Re-reads the saved chains (and built-in Default presets) into the list, keeping (or moving to) the name given.
function SFChainEditor:refreshSaved(select)
    if not self.savedCombo then
        return
    end
    local player = self:player()
    local keep = select
    self.savedCombo:clear()
    local saved = player and SF.getSavedChains(player) or {}
    local presets = SF.getPresetChains and SF.getPresetChains() or {}
    self.presetNames = {}
    for _, p in ipairs(presets) do
        self.presetNames[p.name] = true
    end
    self.savedHas = (#saved + #presets) > 0
    self.savedPlaceholder = false
    if not self.savedHas then
        self.savedCombo:addOption(getText("UI_SF_SavedNone"))
    elseif not keep then
        -- The chain in use isn't a saved one: say so first, picked.
        self.savedPlaceholder = true
        self.savedCombo:addOption(getText("UI_SF_SavedUnsaved"))
    end
    for _, entry in ipairs(saved) do
        self.savedCombo:addOption(entry.name)
    end
    for _, entry in ipairs(presets) do
        if not (player and SF.getSavedChain(player, entry.name)) then
            self.savedCombo:addOption(entry.name)
        end
    end
    self.savedCombo.selected = 1
    if keep then
        self.savedCombo:select(keep)
    end
    self:updateSavedButtons()
end

function SFChainEditor:isPresetSelected()
    local name = self:savedName()
    local player = self:player()
    return name ~= nil and self.presetNames and self.presetNames[name] == true
        and not (player and SF.getSavedChain(player, name))
end

function SFChainEditor:updateSavedButtons()
    if not self.savedCombo then
        return
    end
    local picked = self:savedName() ~= nil and not self:isPresetSelected()
    local full = #self.chain >= 1 and #self.chain <= SF.maxChainLength()
    self.updateButton:setEnable(picked and full)
    self.renameButton:setEnable(picked)
    self.deleteButton:setEnable(picked)
    self.saveAsButton:setEnable(full)
end

local function sayBad(player, text)
    if player and HaloTextHelper and HaloTextHelper.addBadText then
        HaloTextHelper.addBadText(player, text)
    end
end

-- Picking a saved chain or built-in preset uses it at once, and puts it in the swings. One with a move that isn't
-- loaded can't be used: the pick goes back to the chain in use.
-- The picked chain (preset or saved) put in use, the technique's or the player's: returns it, and whether it took.
local function usePicked(editor, player, name, isPreset)
    local picked = isPreset and (SF.getPresetChain and SF.getPresetChain(name)) or SF.getSavedChain(player, name)
    local ok
    if isPreset then
        if picked then
            ok = editor.technique and SF.setTechniqueChain(player, editor.technique, picked)
                or (not editor.technique and pcall(SF.setChain, player, picked))
        end
    else
        ok = editor.technique and (picked and SF.setTechniqueChain(player, editor.technique, picked))
            or (not editor.technique and SF.useSavedChain(player, name))
    end
    return picked, ok
end

function SFChainEditor:onSavedPicked()
    local player = self:player()
    local name = self:savedName()
    if not player or not name then
        self:updateSavedButtons()
        return
    end
    local isPreset = self:isPresetSelected()
    local picked, ok = usePicked(self, player, name, isPreset)
    if not ok or not picked then
        sayBad(player, getText("UI_SF_SavedCantUse", name))
        self:refreshSaved(self:currentSavedName(player))
        return
    end
    if self.technique then
        self.techniqueSavedName = isPreset and nil or name
    end
    self.chain = picked
    self.slot, self.top = 1, 1
    self:updateSlots()
    self:showMove(self.chain[1])
    self:refreshSaved(name)
end

-- Update: the swings as they are, kept under the picked name, and in use.
function SFChainEditor:onSavedUpdate()
    local player = self:player()
    local name = self:savedName()
    if not player or not name then
        return
    end
    local kept, problem = SF.saveChain(player, name, self.chain)
    if kept then
        if self.technique then
            SF.setTechniqueChain(player, self.technique, self.chain)
            self.techniqueSavedName = kept
        else
            SF.useSavedChain(player, kept)
        end
    else
        sayBad(player, tostring(problem))
    end
    self:refreshSaved(kept or name)
end

-- A text box asking for a name; onName(name) runs on OK.
function SFChainEditor:askName(title, default, onName)
    local w, h = 280, 120
    local box = ISTextBox:new(self:getAbsoluteX() + (self.width - w) / 2, self:getAbsoluteY() + (self.height - h) / 2,
        w, h, title, default or "", self, function(_, button)
            if button.internal == "OK" then
                onName(button.parent.entry:getText())
            end
        end, self.playerNum)
    box:initialise()
    box:addToUIManager()
    self.nameBox = box
    return box
end

function SFChainEditor:onSavedSaveAs()
    self:askName(getText("UI_SF_SavedSaveAs_prompt"), self:savedName() or "", function(name)
        local player = self:player()
        if not player then
            return
        end
        local kept, problem = SF.saveChain(player, name, self.chain)
        if kept then
            if self.technique then
                SF.setTechniqueChain(player, self.technique, self.chain)
                self.techniqueSavedName = kept
            else
                SF.useSavedChain(player, kept)
            end
        else
            sayBad(player, tostring(problem))
        end
        self:refreshSaved(kept or self:currentSavedName(player))
    end)
end

function SFChainEditor:onSavedRename()
    local from = self:savedName()
    if not from then
        return
    end
    self:askName(getText("UI_SF_SavedRename_prompt", from), from, function(name)
        local player = self:player()
        if not player then
            return
        end
        local kept, problem = SF.renameChain(player, from, name)
        if kept and self.technique and self.techniqueSavedName == from then
            self.techniqueSavedName = kept
        elseif not kept then
            sayBad(player, tostring(problem))
        end
        self:refreshSaved(self:currentSavedName(player))
    end)
end

function SFChainEditor:onSavedDelete()
    local name = self:savedName()
    if not name then
        return
    end
    local w, h = 280, 120
    local dialog = ISModalDialog:new(self:getAbsoluteX() + (self.width - w) / 2,
        self:getAbsoluteY() + (self.height - h) / 2, w, h, getText("UI_SF_SavedDelete_prompt", name), true, self,
        function(_, button)
            if button.internal == "YES" then
                local player = self:player()
                if player then
                    SF.deleteChain(player, name)
                end
                if self.technique and self.techniqueSavedName == name then
                    self.techniqueSavedName = nil
                end
                self:refreshSaved(self:currentSavedName(player))
            end
        end, self.playerNum)
    dialog:initialise()
    dialog:addToUIManager()
    self.deleteDialog = dialog
end

-- Keeps the selected swing among the ones shown, and the window within the chain.
function SFChainEditor:keepInView()
    local count = math.max(#self.chain, 1)
    if self.slot > count then
        self.slot = count
    end
    if self.slot < self.top then
        self.top = self.slot
    elseif self.slot > self.top + self.slotCount - 1 then
        self.top = self.slot - self.slotCount + 1
    end
    self.top = math.max(1, math.min(self.top, count - self.slotCount + 1))
end

function SFChainEditor:updateSlots()
    if not self.pose then
        self:keepInView()
    end
    for i, b in ipairs(self.slotButtons) do
        local n = self.top + i - 1
        local shown = self.pose ~= nil or n <= #self.chain
        b:setVisible(shown)
        if shown then
            local mark = n == self.slot and "> " or "   "
            local entry = self.byId[self.chain[n]]
            local grip = gripLabel(entry and entry.grip)
            local text = self.pose and self:label(self.chain[n]) or
                getText("UI_SF_ChainSwing", n, self:label(self.chain[n]))
            b:setTitle(mark .. text .. (grip ~= "" and ("  [" .. grip .. "]") or ""))
        end
    end
    local max = SF.maxChainLength()
    self.saveButton:setEnable(self.pose ~= nil or (#self.chain >= 1 and #self.chain <= max))
    if self.addButton then
        self.addButton:setEnable(#self.chain < max)
        self.removeButton:setEnable(#self.chain > 1)
    end
    self:updateSavedButtons()
end

-- Add swing: a copy of the selected swing goes after it, and is selected.
function SFChainEditor:onAddSwing()
    if #self.chain >= SF.maxChainLength() then
        return
    end
    local copy = self.chain[self.slot] or (self.moves[1] and self.moves[1].id)
    table.insert(self.chain, self.slot + 1, copy)
    self.slot = self.slot + 1
    self:updateSlots()
    self:showMove(copy)
end

-- Remove swing: the selected swing goes; the one after it (or before, at the end) is selected.
function SFChainEditor:onRemoveSwing()
    if #self.chain <= 1 then
        return
    end
    table.remove(self.chain, self.slot)
    self:updateSlots()
    self:showMove(self.chain[self.slot])
end

-- The mouse wheel over the swings scrolls them.
function SFChainEditor:onMouseWheel(del)
    if self.pose or #self.chain <= self.slotCount then
        return false
    end
    local y = self:getMouseY()
    if y < self.slotsTop or y > self.slotsBottom then
        return false
    end
    self.top = math.max(1, math.min(self.top + (del > 0 and 1 or -1), #self.chain - self.slotCount + 1))
    if self.slot < self.top then
        self.slot = self.top
    elseif self.slot > self.top + self.slotCount - 1 then
        self.slot = self.top + self.slotCount - 1
    end
    self:updateSlots()
    return true
end

-- showMove(id): the preview plays it.
function SFChainEditor:showMove(id)
    self.previewMove = id
    local entry = self.byId[id]
    self.preview:play(entry and entry.clip)
end

function SFChainEditor:onSlot(button)
    self.slot = self.pose and 1 or (self.top + button.internal - 1)
    self:updateSlots()
    self:showMove(self.chain[self.slot])
end

-- An entry clicked: it goes in the selected swing, and the next swing is selected. Headings do nothing.
function SFChainEditor:onPick(row)
    if not row or not row.move then
        return
    end
    self.chain[self.slot] = row.move.id
    self.slot = self.slot % #self.chain + 1
    self:updateSlots()
    self:showMove(row.move.id)
end

function SFChainEditor:finish()
    self:setVisible(false)
    self:removeFromUIManager()
    if SFChainEditor.instance == self then
        SFChainEditor.instance = nil
    end
    if self.prevJoypadFocus and setJoypadFocus and JoypadState and JoypadState.players
            and JoypadState.players[(self.playerNum or 0) + 1] then
        setJoypadFocus(self.playerNum, self.prevJoypadFocus)
    end
    if self.onDone then
        self.onDone()
    end
end

function SFChainEditor:onSave()
    local player = self:player()
    if player then
        if self.pose then
            SF["set" .. self.pose .. "Pose"](player, self.itemKey, self.chain[1])
        elseif self.technique then
            SF.setTechniqueChain(player, self.technique, self.chain)
        else
            -- Unchanged from the saved chain in use: it stays that one.
            local name = SF.getChainName(player)
            if name and sameRefs(self.chain, SF.getSavedChain(player, name)) then
                SF.useSavedChain(player, name)
            else
                SF.setChain(player, self.chain)
            end
        end
    end
    self:finish()
end

function SFChainEditor:onOwn()
    local player = self:player()
    if player then
        if self.pose then
            SF["set" .. self.pose .. "Pose"](player, self.itemKey, nil)
        elseif self.technique then
            SF.setTechniqueChain(player, self.technique, nil) -- back to the ability's own moves
        else
            local chain = SF.defaultChain(player, player:getPrimaryHandItem())
            if chain then
                self.chain = chain
                self.slot, self.top = 1, 1
                self:updateSlots()
                self:showMove(chain[1])
            end
            return
        end
    end
    self:finish()
end

function SFChainEditor:onCancel()
    self:finish()
end

function SFChainEditor.drawRow(list, y, item, alt)
    local editor = list.editor
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    if row.heading then
        list:drawText(item.text, 4, textY, COLOR.group.r, COLOR.group.g, COLOR.group.b, 1, UIFont.Small)
        return y + item.height
    end
    local c = COLOR.text
    for _, id in ipairs(editor.chain) do
        if id == row.move.id then
            c = COLOR.inChain
        end
    end
    list:drawText(item.text, INDENT, textY, c.r, c.g, c.b, 1, UIFont.Small)
    local grip = gripLabel(row.move.grip)
    if grip ~= "" then
        local width = getTextManager():MeasureStringX(UIFont.Small, grip)
        local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
        list:drawText(grip, right, textY, COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    end
    return y + item.height
end

-- The title: the pose's (for the item), the technique's (for the ability), else the chain's.
local function editorTitle(editor)
    return editor.pose and getText("UI_SF_" .. editor.pose .. "Title", editor.itemName or tostring(editor.itemKey))
        or editor.technique and getText("UI_SF_TechniqueTitle",
            tr((SF.getAbility(editor.technique) or {}).name or editor.technique))
        or getText("UI_SF_ChainTitle")
end

-- The preview's caption: the move's name, saying so when it has no clip to preview.
local function previewCaption(editor)
    local entry = editor.previewMove and editor.byId[editor.previewMove]
    local caption = entry and tr(entry.name) or tostring(editor.previewMove or "")
    if entry and not entry.clip then
        caption = getText("UI_SF_ChainNoPreview", caption)
    end
    return caption
end

function SFChainEditor:render()
    ISPanelJoypad.render(self)
    local title = editorTitle(self)
    self:drawText(title, PAD, PAD, COLOR.title.r, COLOR.title.g, COLOR.title.b, 1, UIFont.Small)
    self:drawText(getText(self.pose and ("UI_SF_" .. self.pose .. "Help") or "UI_SF_ChainHelp"), PAD,
        PAD + FONT_HGT_SMALL, COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    if self.countX then
        self:drawText(getText("UI_SF_ChainCount", #self.chain, SF.maxChainLength()), self.countX, self.countY,
            COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    end
    local p = self.preview
    if p then
        self:drawTextCentre(previewCaption(self), p.x + p.width / 2, self.previewY,
            COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    end
end

-- Gamepad navigation (ISPanelJoypad conventions; untested on hardware until reported).
function SFChainEditor:onGainJoypadFocus(joypadData)
    if ISPanelJoypad.onGainJoypadFocus then ISPanelJoypad.onGainJoypadFocus(self, joypadData) end
    if self.clearJoypadButtonsList then
        self:clearJoypadButtonsList()
    else
        self.joypadButtonsY = {}
    end
    local row = { self.saveButton, self.ownButton, self.cancelButton }
    if self.insertNewListOfButtons then
        self:insertNewListOfButtons(row)
    else
        self.joypadButtonsY[1] = row
    end
    self.joypadIndexY, self.joypadIndex = 1, 1
    self.joypadButtons = self.joypadButtonsY[1] or {}
    if self.joypadButtons[1] and self.joypadButtons[1].setJoypadFocused then
        self.joypadButtons[1]:setJoypadFocused(true, joypadData)
    end
end

local function stepEditorList(editor, delta)
    local list = editor.list
    local items = list and list.items
    if not items or #items == 0 then return end
    local count = #items
    local cur = list.selected or 0
    for step = 1, count do
        local idx = ((cur - 1 + delta * step) % count) + 1
        local row = items[idx] and items[idx].item
        if row and row.kind == "move" and row.move then
            list.selected = idx
            if list.ensureVisible then list:ensureVisible(idx) end
            editor:showMove(row.move.id)
            return
        end
    end
end

function SFChainEditor:onJoypadDirUp(joypadData)
    stepEditorList(self, -1)
end

function SFChainEditor:onJoypadDirDown(joypadData)
    stepEditorList(self, 1)
end

-- Y: the list's selected row goes in the selected swing.
local function pickSelected(editor)
    local idx = editor.list and editor.list.selected
    local entry = idx and editor.list.items and editor.list.items[idx]
    if entry and entry.item then
        editor:onPick(entry.item)
    end
end

-- LB and RB step the selected swing back and on (around the chain): -1, 1, or nil for another button.
local function bumperStep(button)
    if button == Joypad.LBumper then
        return -1
    elseif button == Joypad.RBumper then
        return 1
    end
    return nil
end

function SFChainEditor:onJoypadDown(button, joypadData)
    if Joypad and button == Joypad.BButton then
        self:onCancel()
        return
    end
    if Joypad and button == Joypad.YButton then
        pickSelected(self)
        return
    end
    local step = Joypad and not self.pose and #self.chain > 1 and bumperStep(button)
    if step then
        self.slot = ((self.slot - 1 + step) % #self.chain) + 1
        self:updateSlots()
        self:showMove(self.chain[self.slot])
        return
    end
    if ISPanelJoypad.onJoypadDown then ISPanelJoypad.onJoypadDown(self, button, joypadData) end
end

-- open(playerNum, options, onDone): shows the editor (options: { mode = "chain" }, or { mode = "guard" | "rest", item,
-- itemName }), in place of any editor already open. onDone runs when it closes, however it closes.
function SFChainEditor.open(playerNum, options, onDone)
    if SFChainEditor.instance then
        SFChainEditor.instance:finish()
    end
    if type(options) ~= "table" then
        options = { mode = "chain" }
    end
    local x = (getCore():getScreenWidth() - WIDTH) / 2
    local editor = SFChainEditor:new(x, 120, playerNum, options, onDone)
    editor:initialise()
    editor:addToUIManager()
    SFChainEditor.instance = editor
    local jp = JoypadState and JoypadState.players and JoypadState.players[(playerNum or 0) + 1]
    if jp and setJoypadFocus then
        editor.prevJoypadFocus = jp.focus
        setJoypadFocus(playerNum, editor)
    end
    return editor
end

return SFChainEditor
