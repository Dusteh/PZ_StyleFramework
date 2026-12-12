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
-- pose, Stock is the game's own animation, and Default forgets the pick. The saved chains row keeps named chains of
-- the player's own (SF.saveChain): picking one makes it the chain in use at once (SF.useSavedChain) and puts it in
-- the swings; Update keeps the swings as they are under the picked name (and in use); Save as... names them, and uses
-- them;
-- Rename... and Delete (asked first). One editor at a time.
--
-- Like the page it reads and writes only through the public API (SF.chainMoves, SF.getChain, SF.getCombo,
-- The swings show SLOT_ROWS at a time; the mouse wheel over them scrolls, and the selected swing is kept in view. Add
-- swing puts a copy of the selected swing after it, up to SF.maxChainLength() (the Moves per Chain sandbox option);
-- Remove swing takes the selected one out, down to one.
--
-- SF.setChain; SF.getGuardPoses, SF.getGuardPose, SF.setGuardPose, and the same for every kind of pose).
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_Moves"
-- The parts (each returns its functions; loading one needs nothing from the editor): the shared sizes and text
-- helpers, the saved chains row, the preview, the drawing, and gamepad navigation.
local Common = require "StyleFramework/SF_ChainEditorCommon"
local Saved = require "StyleFramework/SF_ChainEditorSaved"
local Preview = require "StyleFramework/SF_ChainEditorPreview"
local Draw = require "StyleFramework/SF_ChainEditorDraw"
local Joy = require "StyleFramework/SF_ChainEditorJoypad"

local FONT_HGT_SMALL, PAD, LIST_W, WIDTH = Common.FONT_HGT_SMALL, Common.PAD, Common.LIST_W, Common.WIDTH
local ROW_HGT, LIST_ROWS, BUTTON_HGT, SLOT_ROWS = Common.ROW_HGT, Common.LIST_ROWS, Common.BUTTON_HGT, Common.SLOT_ROWS
local tr, gripLabel, sameRefs = Common.tr, Common.gripLabel, Saved.sameRefs

local SFChainEditor = ISPanelJoypad:derive("SFChainEditor")
SFChainEditor.instance = nil
Saved.install(SFChainEditor)
Preview.install(SFChainEditor)
Draw.install(SFChainEditor)
Joy.install(SFChainEditor)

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

-- options: { mode = "chain" } or { mode = a pose kind ("guard", "rest", ...), item = a hold (SF.getHold), itemName =
-- its shown name }.
-- a pose mode and its name in the API and text keys
local POSE_MODES = require("StyleFramework/SF_StyleView").POSE_NAMES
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

-- What a pose not known yet takes: its own words (text, a key, or a function giving them), else just that it's locked.
local function lockedText(pose)
    local text = pose.locked
    if type(text) == "function" then
        local ok, said = pcall(text)
        text = ok and said or nil
    end
    return text and tr(text) or getText("UI_SF_Pose_Locked")
end

-- The entries the list offers, each { id, name, group, clip, grip, locked }: locked says what a pose still to be earned
-- takes. It's listed and previewed, but can't be picked.
function SFChainEditor:entries(player)
    local list = {}
    if self.pose then
        -- Stock first, then the poses that fit what's held.
        list[1] = { id = SF.STOCK_POSE, name = "UI_SF_Pose_Stock", group = "UI_SF_PoseGroup_Stock" }
        for _, pose in ipairs(SF["get" .. self.pose .. "Poses"](self.itemKey)) do
            list[#list + 1] = { id = pose.id, name = pose.name, group = pose.group, clip = pose.clip,
                grip = pose.grip, locked = player and not SF.poseKnown(player, pose) and lockedText(pose) or nil }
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
        editor.chain = { pose and pose.id or SF.STOCK_POSE }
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
    Preview.create(self, player, top, y)
    createBottomRow(self, y)
    self:updateSlots()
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
    if row.move.locked then
        self:showMove(row.move.id)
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
