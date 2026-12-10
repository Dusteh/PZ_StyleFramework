-- The chain editor's saved chains row (SF_ChainEditor.lua requires this module and installs its methods): a list of
-- the player's named chains (SF.getSavedChains), the one in use picked (SF.getChainName). Picking one uses it.
-- Update (the swings as they are, under the picked name), Save as... (under a new name, then used), Rename... and
-- Delete (asked first). A chain in use that isn't saved shows as the list's first entry. Returns install(class) and
-- sameRefs; loading it only defines them (it needs nothing from the editor: install is passed the class).
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISTextBox"
require "ISUI/ISModalDialog"
local SF = require "StyleFramework/SF_Moves"
local Common = require "StyleFramework/SF_ChainEditorCommon"

local PAD, WIDTH, BUTTON_HGT = Common.PAD, Common.WIDTH, Common.BUTTON_HGT

local SAVED_COMBO_W = 200

local Saved = {}
local Methods = {} -- the editor's methods, installed on its class

function Methods:createSavedRow(y)
    self.savedCombo = ISComboBox:new(PAD, y, SAVED_COMBO_W, BUTTON_HGT, self, self.onSavedPicked)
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
    self.updateButton = button(1, "UI_SF_SavedUpdate", self.onSavedUpdate)
    self.saveAsButton = button(2, "UI_SF_SavedSaveAs", self.onSavedSaveAs)
    self.renameButton = button(3, "UI_SF_SavedRename", self.onSavedRename)
    self.deleteButton = button(4, "UI_SF_SavedDelete", self.onSavedDelete)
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
Saved.sameRefs = sameRefs

-- The name of the saved chain in use, or nil.
function Methods:currentSavedName(player)
    return player and SF.getChainName(player) or nil
end

-- The name picked in the list, or nil (none saved, or the unsaved entry picked).
function Methods:savedName()
    if not self.savedCombo or not self.savedHas then
        return nil
    end
    if self.savedPlaceholder and self.savedCombo.selected == 1 then
        return nil
    end
    return self.savedCombo:getSelectedText()
end

-- Re-reads the saved chains (and built-in Default presets) into the list, keeping (or moving to) the name given.
function Methods:refreshSaved(select)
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

function Methods:isPresetSelected()
    local name = self:savedName()
    local player = self:player()
    return name ~= nil and self.presetNames and self.presetNames[name] == true
        and not (player and SF.getSavedChain(player, name))
end

function Methods:updateSavedButtons()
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
-- The picked chain (preset or saved) put in use: returns it, and whether it took.
local function usePicked(player, name, isPreset)
    if not isPreset then
        return SF.getSavedChain(player, name), SF.useSavedChain(player, name)
    end
    local picked = SF.getPresetChain and SF.getPresetChain(name)
    return picked, picked ~= nil and pcall(SF.setChain, player, picked)
end

function Methods:onSavedPicked()
    local player = self:player()
    local name = self:savedName()
    if not player or not name then
        self:updateSavedButtons()
        return
    end
    local isPreset = self:isPresetSelected()
    local picked, ok = usePicked(player, name, isPreset)
    if not ok or not picked then
        sayBad(player, getText("UI_SF_SavedCantUse", name))
        self:refreshSaved(self:currentSavedName(player))
        return
    end
    self.chain = picked
    self.slot, self.top = 1, 1
    self:updateSlots()
    self:showMove(self.chain[1])
    self:refreshSaved(name)
end

-- Update: the swings as they are, kept under the picked name, and in use.
function Methods:onSavedUpdate()
    local player = self:player()
    local name = self:savedName()
    if not player or not name then
        return
    end
    local kept, problem = SF.saveChain(player, name, self.chain)
    if kept then
        SF.useSavedChain(player, kept)
    else
        sayBad(player, tostring(problem))
    end
    self:refreshSaved(kept or name)
end

-- A text box asking for a name; onName(name) runs on OK.
function Methods:askName(title, default, onName)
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

function Methods:onSavedSaveAs()
    self:askName(getText("UI_SF_SavedSaveAs_prompt"), self:savedName() or "", function(name)
        local player = self:player()
        if not player then
            return
        end
        local kept, problem = SF.saveChain(player, name, self.chain)
        if kept then
            SF.useSavedChain(player, kept)
        else
            sayBad(player, tostring(problem))
        end
        self:refreshSaved(kept or self:currentSavedName(player))
    end)
end

function Methods:onSavedRename()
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
        if not kept then
            sayBad(player, tostring(problem))
        end
        self:refreshSaved(self:currentSavedName(player))
    end)
end

function Methods:onSavedDelete()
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
                self:refreshSaved(self:currentSavedName(player))
            end
        end, self.playerNum)
    dialog:initialise()
    dialog:addToUIManager()
    self.deleteDialog = dialog
end

-- install(class): the saved chains row's methods, on the editor's class.
function Saved.install(class)
    for name, fn in pairs(Methods) do
        class[name] = fn
    end
end

return Saved
