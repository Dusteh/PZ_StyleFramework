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
--   Walking, Sneak walking: the same
--   SF HK 1 — action/animation chain
--     [Arcane Bolt]
--   SF HK 2 ...  SF HK 3 ...
--   Progress (once a progression track concerns the player: SF_ProgressionView.lua)
--     [Tracks and enhancements]
--   (the last-clicked selection's description and state)
--
-- - Attack's ability is the school (the chosen layer, on a focus only); its chain is the player's attack chain
--   (SF.getChain), edited in the chain editor (SF_ChainEditor.lua).
-- - Guard, aim, sneak, rest and walk chains are the poses of what's held (SF_Poses.lua), shown as chains of one step
--   for now; the editor picks them. Each is Stock, the game's own, until the player picks another. Their ability
--   buttons are placeholders until the guard's block pick lands.
-- - SF HK 1..3 are the shared ability slots; the ability button opens the ability picker (the old Abilities tab,
--   folded in here) to put an ability in that slot. What an ability plays isn't picked here: it's the
--   ability's own, or the attack chain where its mod says so.
-- - The ability and school pickers are sub-views of this page (no separate window or tab). The chain editor stays a
--   window. Everything is read and written through the public API, so another mod could build its own page the same
--   way.
require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Moves"
require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"
local SFChainEditor = require "StyleFramework/SF_ChainEditor"
local SFAbilityPicker = require "StyleFramework/SF_AbilityPicker"
local SFProgressionView = require "StyleFramework/SF_ProgressionView"
local SFStyleView = require "StyleFramework/SF_StyleView"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "StyleFramework/SF_API"
-- The page's parts (SF_StylePage*.lua): the shared sizes and helpers, the school and block pickers, the sections and
-- the detail lines. Each returns a table and needs nothing from the page when it loads.
local Common = require "StyleFramework/SF_StylePageCommon"
local Pickers = require "StyleFramework/SF_StylePagePickers"
local Sections = require "StyleFramework/SF_StylePageSections"
local Details = require "StyleFramework/SF_StylePageDetails"

local FONT_HGT_SMALL, PAD, WIDTH = Common.FONT_HGT_SMALL, Common.PAD, Common.WIDTH
local DETAIL_LINES, COLOR, focusJoypad = Common.DETAIL_LINES, Common.COLOR, Common.focusJoypad
local REFRESH_EVERY = 20 -- frames between re-reading what's held and chosen while the page is shown

-- The view model and text helpers live in SF_StyleView.lua.
local tr, slotLabel, heldName = SFStyleView.tr, SFStyleView.slotLabel, SFStyleView.heldName
local readView = SFStyleView.readView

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
    self.mainHeight = Sections.addSections(self, SFStylePage)
    self.abilityPicker = Sections.addPicker(self, SFAbilityPicker)
    self.layerPicker = Sections.addPicker(self, Pickers.layer)
    self.blockPicker = Sections.addPicker(self, Pickers.block)
    self.progressionView = Sections.addPicker(self, SFProgressionView)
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
function SFStylePage:setView(view, slot, group, targetItem)
    self.view = view
    local main = view == "main"
    for _, pair in pairs(self.mainButtons) do
        pair.ability:setVisible(main)
        if pair.chain then
            pair.chain:setVisible(main)
        end
    end
    self.abilityPicker:setVisible(view == "abilities")
    self.layerPicker:setVisible(view == "layers")
    self.blockPicker:setVisible(view == "block" or view == "sneak")
    self.progressionView:setVisible(view == "progression")
    if view == "abilities" then
        self.abilityPicker:open(slot, group, targetItem)
    elseif view == "layers" then
        self.layerPicker:refresh(true)
    elseif view == "block" or view == "sneak" then
        self.blockPicker.mode = view
        self.blockPicker:refresh(true)
    elseif view == "progression" then
        self.progressionView:refresh(true)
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
        elseif view == "progression" then
            h = self.progressionView.fullHeight
            sub = self.progressionView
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

function SFStylePage:openItemAbilities(item, slot, group)
    self:setView("abilities", slot, group, item)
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

function SFStylePage:openProgression()
    self:setView("progression")
end

function SFStylePage:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    if self.view == "progression" then
        self.progressionView:refresh(force)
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

-- The section buttons' titles, enablement and layout (SF_StylePageSections.lua).
SFStylePage.updateMain = Sections.updateMain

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

function SFStylePage:onWalkAbility() end
function SFStylePage:onWalkChain()
    self.mainSelected = { kind = "walk" }
    self:openPose("walk")
end

function SFStylePage:onSneakWalkAbility() end
function SFStylePage:onSneakWalkChain()
    self.mainSelected = { kind = "sneakWalk" }
    self:openPose("sneakWalk")
end

function SFStylePage:openPose(kind)
    local view = self.viewData or {}
    SFChainEditor.open(self.playerNum, { mode = kind, item = view.hold, itemName = view.holdName },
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

-- The detail lines for the last-clicked main selection (SF_StylePageDetails.lua).
SFStylePage.detailLines = Details.detailLines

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
                self:drawText(head.text, head.x or PAD, head.y, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1,
                    UIFont.Small)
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
    elseif self.view == "progression" then
        joypadData.focus = self.progressionView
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
