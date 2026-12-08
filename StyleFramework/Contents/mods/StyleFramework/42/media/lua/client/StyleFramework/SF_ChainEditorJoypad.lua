-- The chain editor's gamepad navigation (SF_ChainEditor.lua requires this module and installs its methods;
-- ISPanelJoypad conventions; untested on hardware until reported). Returns install(class); loading it only defines its
-- functions (it needs nothing from the editor: install is passed the class).
local Joy = {}

local function onGainJoypadFocus(self, joypadData)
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

local function onJoypadDirUp(self, joypadData)
    stepEditorList(self, -1)
end

local function onJoypadDirDown(self, joypadData)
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

local function onJoypadDown(self, button, joypadData)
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

-- install(class): the gamepad methods, on the editor's class.
function Joy.install(class)
    class.onGainJoypadFocus = onGainJoypadFocus
    class.onJoypadDirUp = onJoypadDirUp
    class.onJoypadDirDown = onJoypadDirDown
    class.onJoypadDown = onJoypadDown
end

return Joy
