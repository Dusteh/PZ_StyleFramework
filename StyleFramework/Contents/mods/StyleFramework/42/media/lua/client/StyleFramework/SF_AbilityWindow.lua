-- The Abilities window: every ability a player knows, from every mod, under its mod's group heading, with what each
-- costs, and which of the shared slots holds it. Opened with the Abilities key (unbound by default, SF_AbilityInput.lua)
-- or "Abilities" on the right-click menu once one is known; a mod can open it on its own group
-- (SF.toggleAbilities(character, group), with a button back to all). Each ability has a button per slot to put it
-- there (pressing its own slot again takes it out) and a Use button, so controller players can use them from here.
-- The mouse wheel scrolls a list longer than the window.
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_AbilityInput"

SFAbilityWindow = ISCollapsableWindow:derive("SFAbilityWindow")

local PAD = 12
local ROW = 84
local HEAD = 24
local WIDTH = 480
local LIST_HEIGHT = ROW * 4 + HEAD * 2 -- what the list shows at once; more scrolls
local FONT = UIFont.Small
local FONT_H = getTextManager():getFontHeight(UIFont.Small)
local TITLE_FONT = UIFont.Medium

local windows = {} -- playerNum -> window

-- The rows: a heading per group, then its known abilities. group limits it to one group.
local function entries(character, group)
    local out = {}
    for _, g in ipairs(SF.getAbilityGroups()) do
        if group == nil or g == group then
            local known = SF.knownAbilities(character, g)
            if #known > 0 then
                out[#out + 1] = { group = g, height = HEAD }
                for _, ability in ipairs(known) do
                    out[#out + 1] = { ability = ability, height = ROW }
                end
            end
        end
    end
    return out
end

function SFAbilityWindow:listTop()
    return self:titleBarHeight() + PAD + FONT_H * 2 + PAD + (self.group and FONT_H + 10 or 0)
end

function SFAbilityWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.allButton = ISButton:new(PAD, self:titleBarHeight() + PAD + FONT_H * 2 + 4, 110, FONT_H + 6,
        getText("UI_SF_Abilities_ShowAll"), self, SFAbilityWindow.onShowAll)
    self.allButton:initialise()
    self:addChild(self.allButton)
    self:rebuild()
end

-- Rebuilds the visible rows' buttons (abilities learned, a scroll, a slot changed).
function SFAbilityWindow:rebuild()
    for _, child in ipairs(self.rowButtons or {}) do
        self:removeChild(child)
    end
    self.rowButtons = {}
    self.allButton:setVisible(self.group ~= nil)
    self.entries = entries(self.character, self.group)
    self.knownCount = #SF.knownAbilities(self.character)
    self.first = math.max(1, math.min(self.first or 1, #self.entries))
    self.visible = {}
    local top = self:listTop()
    local y = top
    for i = self.first, #self.entries do
        local entry = self.entries[i]
        if y + entry.height > top + LIST_HEIGHT then
            break
        end
        self.visible[#self.visible + 1] = { entry = entry, y = y }
        if entry.ability then
            local x = WIDTH - PAD
            local use = ISButton:new(x - 56, y + 4, 56, FONT_H + 6, getText("UI_SF_Abilities_Use"), self,
                SFAbilityWindow.onUse)
            use.ability = entry.ability
            use:initialise()
            self:addChild(use)
            self.rowButtons[#self.rowButtons + 1] = use
            x = x - 56 - 8
            for slot = SF.ABILITY_SLOTS, 1, -1 do
                local b = ISButton:new(x - 28, y + 4, 28, FONT_H + 6, tostring(slot), self, SFAbilityWindow.onSlot)
                b.ability, b.slot = entry.ability, slot
                b:initialise()
                self:addChild(b)
                self.rowButtons[#self.rowButtons + 1] = b
                x = x - 28 - 4
            end
        end
        y = y + entry.height
    end
    self:setHeight(top + LIST_HEIGHT + PAD)
end

function SFAbilityWindow:onMouseWheel(del)
    local before = self.first
    self.first = math.max(1, math.min((self.first or 1) + (del > 0 and 1 or -1), math.max(#self.entries, 1)))
    if self.first ~= before then
        self:rebuild()
    end
    return true
end

function SFAbilityWindow:onShowAll()
    self.group, self.first = nil, 1
    self:rebuild()
end

function SFAbilityWindow:onSlot(button)
    local current = SF.getAbilitySlotId(self.character, button.slot)
    if current == button.ability.id then
        SF.setAbilitySlot(self.character, button.slot, nil)
    else
        SF.setAbilitySlot(self.character, button.slot, button.ability.id)
    end
end

function SFAbilityWindow:onUse(button)
    SF.useAbilityWithFeedback(self.character, button.ability.id)
end

function SFAbilityWindow:update()
    ISCollapsableWindow.update(self)
    if #SF.knownAbilities(self.character) ~= self.knownCount then
        self:rebuild()
    end
end

local function costText(character, ability)
    local cost = SF.abilityCost(character, ability, SF.isHeavyMode(character) == true)
    local parts = {}
    for _, id in ipairs(SF._Abilities.resourceOrder()) do
        if cost[id] and cost[id] > 0 then
            parts[#parts + 1] = getText(SF.getResource(id).name) .. " " .. SF.formatResource(id, cost[id])
        end
    end
    local text = getText("UI_SF_Abilities_Cooldown", string.format("%.1f", SF.abilityCooldown(character, ability)))
    if #parts > 0 then
        text = table.concat(parts, ", ") .. "    " .. text
    end
    local left = SF.abilityCooldownLeft(character, ability.id)
    if left > 0 then
        text = text .. "    " .. getText("UI_SF_Ability_Recharging", string.format("%.1f", left))
    end
    return text
end

function SFAbilityWindow:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then
        return
    end
    local y = self:titleBarHeight() + PAD
    -- The slots and their keys.
    local parts = {}
    for slot = 1, SF.ABILITY_SLOTS do
        local id = SF.getAbilitySlotId(self.character, slot)
        local ability = SF.getAbilitySlot(self.character, slot)
        local key = SF.abilitySlotKeyName(slot)
        local what = ability and getText(ability.name)
            or (id and getText("UI_SF_Abilities_Unavailable") or getText("UI_SF_Abilities_Empty"))
        parts[#parts + 1] = tostring(slot) .. (key ~= "" and " [" .. key .. "]" or "") .. ": " .. what
    end
    self:drawText(table.concat(parts, "    "), PAD, y, 0.9, 0.9, 0.95, 1, FONT)
    self:drawText(getText("UI_SF_Abilities_Hint"), PAD, y + FONT_H, 0.6, 0.6, 0.65, 1, FONT)
    local top = self:listTop()
    if #self.entries == 0 then
        self:drawText(getText("UI_SF_Abilities_None"), PAD, top + 8, 0.75, 0.75, 0.8, 1, FONT)
        return
    end
    for _, row in ipairs(self.visible) do
        local entry, ry = row.entry, row.y
        if entry.group then
            self:drawText(getText(entry.group), PAD, ry + 4, 0.95, 0.85, 0.55, 1, FONT)
        else
            local ability = entry.ability
            local c = ability.colour
            self:drawRect(PAD - 4, ry, WIDTH - 2 * PAD + 8, ROW - 6, 0.25, c[1] * 0.3, c[2] * 0.3, c[3] * 0.3)
            self:drawText(getText(ability.name), PAD, ry + 4, c[1], c[2], c[3], 1, TITLE_FONT)
            for _, b in ipairs(self.rowButtons) do
                if b.ability == ability and b.slot and SF.getAbilitySlotId(self.character, b.slot) == ability.id then
                    self:drawRectBorder(b.x - 2, b.y - 2, b.width + 4, b.height + 4, 1, c[1], c[2], c[3])
                end
            end
            local desc = ability.description and getText(ability.description) or ""
            self:drawText(desc, PAD, ry + 4 + getTextManager():getFontHeight(TITLE_FONT), 0.8, 0.8, 0.85, 1, FONT)
            self:drawText(costText(self.character, ability), PAD, ry + ROW - 8 - FONT_H - 4, 0.65, 0.65, 0.7, 1, FONT)
        end
    end
    -- Hints that the list goes on.
    if self.first > 1 then
        self:drawText("^", WIDTH - PAD, top - FONT_H, 0.7, 0.7, 0.75, 1, FONT)
    end
    local last = self.visible[#self.visible]
    if last and self.entries[#self.entries] ~= last.entry then
        self:drawText("v", WIDTH - PAD, top + LIST_HEIGHT - FONT_H, 0.7, 0.7, 0.75, 1, FONT)
    end
end

function SFAbilityWindow:close()
    ISCollapsableWindow.close(self)
    windows[self.character:getPlayerNum()] = nil
    self:removeFromUIManager()
end

function SFAbilityWindow:new(character, group)
    local o = ISCollapsableWindow.new(self, 200, 150, WIDTH, 200)
    o.character = character
    o.group = group
    o.title = getText("UI_SF_Abilities_Title")
    o.resizable = false
    o.entries, o.visible = {}, {}
    return o
end

-- toggleAbilities(character, group): opens the player's Abilities window (on group's abilities only, if given), or
-- closes it if open on the same view. Opening on another group while it's open switches to that group.
function SF.toggleAbilities(character, group)
    local num = character:getPlayerNum()
    local open = windows[num]
    if open then
        if open.group == group then
            open:close()
        else
            open.group, open.first = group, 1
            open:rebuild()
        end
        return
    end
    local w = SFAbilityWindow:new(character, group)
    w:initialise()
    w:addToUIManager()
    windows[num] = w
    if JoypadState.players[num + 1] then
        setJoypadFocus(num, w)
    end
end

Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, _, test)
    if test then
        return
    end
    local character = getSpecificPlayer(playerNum)
    if character and #SF.knownAbilities(character) > 0 then
        context:addOption(getText("UI_SF_Abilities_Title"), character, SF.toggleAbilities)
    end
end)

return SFAbilityWindow
