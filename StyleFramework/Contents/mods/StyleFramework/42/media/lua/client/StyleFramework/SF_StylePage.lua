-- The Styles page: what the player's swings do now, and what they can change.
--
--   Main hand: Katana   Off hand: empty
--   Fighting with: One-handed blade (Main hand)
--   Chain: yours                                    Chain...  /  Default
--     1  Side swing (Two-handed)          Both hands   <- next
--     2  Overhead (One-handed)            Main hand
--     3  cut1 (Photon Sword)              Both hands
--     4  Spear lunge (Spear)              Both hands
--     Heavy: Slam > Cleave
--   Guard: Katana                                   Pick pose...  /  Default
--     Center block (Photon Sword)         Both hands   default
--   At rest: Katana                                 Pick pose...  /  Default
--     Sword at rest (Photon Sword)        Main hand    default
--   Sneaking: Katana                                Pick pose...  /  Default
--     Sword low, sneaking (Photon Sword)  Main hand    default
--     Center block (Photon Sword)         Both hands   default
--   School (on a focus only)                        Choose  /  Clear
--     Fire                                Chosen
--     Ice
--
-- - The chain is the player's (SF.getChain), for every melee weapon; without one, the held style's combo. Each step
--   shows its grip: the hands the weapon moves to before that swing (SF_Grip.lua). The step the next swing plays is
--   marked. Chain... opens the editor (SF_ChainEditor.lua); Default makes the chain the held item's own four swings
--   (SF.defaultChain: its style's combo, else the game's swings for its kind). The heavy line is the held weapon's
--   heavy style's (SF.heavyStyle), whichever grip the chain has it in.
-- - The guard pose is per item, for what the main hand holds (SF.getGuardPose): the player's pick, or the item's
--   style's. Pick pose... opens the editor on the guard poses; Default forgets the pick.
-- - The rest pose works the same way (SF.getRestPose): what the character holds standing or walking, not aiming or
--   guarding, and the hands the weapon rests in. The sneak pose is the same while sneaking (SF.getSneakPose).
-- - The school is the player's chosen layer (SF.chooseLayer), shown only while they hold an item a layer accepts (a
--   focus): it applies to every such item, across the chain.
-- It's a tab of the character info window (SF_InfoTab.lua), and like any tab it can be dragged out into a window.
--
-- It reads everything through the public API, so another mod could build its own page the same way.
require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Moves"
require "StyleFramework/SF_Attacks"
local SFChainEditor = require "StyleFramework/SF_ChainEditor"
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local WIDTH = 460
local ROW_HGT = FONT_HGT_SMALL + 8
local LIST_HGT = ROW_HGT * 14
local DETAIL_LINES = 4
local BUTTON_HGT = FONT_HGT_SMALL + 8
local REFRESH_EVERY = 20 -- frames between re-reading what's held and chosen while the page is shown
local INDENT = 22

local COLOR = {
    head = { r = 0.85, g = 0.8, b = 0.55 },
    active = { r = 0.45, g = 0.9, b = 0.45 },
    pick = { r = 0.9, g = 0.85, b = 0.5 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    idle = { r = 0.6, g = 0.6, b = 0.6 },
    disabled = { r = 0.5, g = 0.5, b = 0.5 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
}

local POSE_NAMES = { guard = "Guard", rest = "Rest", sneak = "Sneak" } -- a pose kind and its name in the API and text keys

local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local function slotLabel(slot)
    return getText("UI_SF_Slot_" .. slot)
end

local function gripLabel(grip)
    local slot = grip and SF.GRIPS[grip]
    return slot and slotLabel(slot) or ""
end

local function heldName(item)
    return item and item:getDisplayName() or getText("UI_SF_Empty")
end

local function stepLabel(step)
    if not step then
        return "?"
    end
    local group = tr(step.group)
    return group ~= "" and (tr(step.name) .. " (" .. group .. ")") or tr(step.name)
end

local SFStylePage = ISPanelJoypad:derive("SFStylePage")

function SFStylePage:new(x, y, playerNum)
    local o = ISPanelJoypad.new(self, x, y, WIDTH, 100)
    o.playerNum = playerNum
    o.background = false
    o.selected = nil -- { kind = "chain" | "guard" | "rest" | "sneak" | "layer", id }
    o.key = nil
    o.countdown = 0
    return o
end

function SFStylePage:createChildren()
    ISPanelJoypad.createChildren(self)
    local y = PAD + FONT_HGT_SMALL * 2 + PAD
    self.list = ISScrollingListBox:new(PAD, y, WIDTH - PAD * 2, LIST_HGT)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFStylePage.drawRow
    self.list:setOnMouseDownFunction(self, SFStylePage.onSelect)
    self:addChild(self.list)

    self.detailY = y + LIST_HGT + PAD
    local buttonY = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
    local buttonW = math.floor((WIDTH - PAD * 3) / 2)
    local function button(i, onclick)
        local b = ISButton:new(PAD + (buttonW + PAD) * (i - 1), buttonY, buttonW, BUTTON_HGT, "", self, onclick)
        b:initialise()
        b:instantiate()
        self:addChild(b)
        return b
    end
    self.firstButton = button(1, SFStylePage.onFirst)
    self.secondButton = button(2, SFStylePage.onSecond)
    self.fullHeight = buttonY + BUTTON_HGT + PAD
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

-- The items held now that a layer accepts (a focus), and the layers the player knows for them.
local function schoolLayers(player, loadout)
    local seen, list = {}, {}
    for _, item in ipairs({ loadout.primary or false, loadout.secondary or false }) do
        if item then
            for _, layer in ipairs(SF.layersFor(item)) do
                if not seen[layer.id] and SF._layerKnown(layer, player) then
                    seen[layer.id] = true
                    list[#list + 1] = layer
                end
            end
        end
    end
    return list
end

-- Reads everything the page shows, as a view table, and a key that changes whenever any of it does.
function SFStylePage:read(player)
    local loadout = SF.getLoadout(player)
    local steps, source = SF.getCombo(player)
    local heavyStyle = SF.heavyStyle(player)
    local next = SF.getNextStep(player)
    local weapon = loadout.primary
    local pose, picked = SF.getGuardPose(player, weapon)
    local rest, restPicked = SF.getRestPose(player, weapon)
    local sneak, sneakPicked = SF.getSneakPose(player, weapon)
    local view = {
        loadout = loadout, slots = SF.describe(player, loadout), steps = steps or {}, source = source,
        own = SF.getChain(player) ~= nil, chainName = SF.getChainName(player), heavyStyle = heavyStyle,
        defaultChain = SF.defaultChain(player, weapon), next = next, weapon = weapon,
        guardKey = SF.itemKey(weapon),
        poses = { guard = { pose = pose, picked = picked }, rest = { pose = rest, picked = restPicked },
            sneak = { pose = sneak, picked = sneakPicked } }, layers = schoolLayers(player, loadout),
        chosen = SF.getChosenLayerId(player),
    }
    local parts = { loadout.signature, tostring(source), next and next.ref or "-", pose and pose.id or "-",
        tostring(picked), rest and rest.id or "-", tostring(restPicked),
        sneak and sneak.id or "-", tostring(sneakPicked), tostring(view.chosen), tostring(view.own), tostring(view.chainName), heavyStyle and heavyStyle.id or "-",
        view.defaultChain and table.concat(view.defaultChain, ",") or "-" }
    for _, step in ipairs(view.steps) do
        parts[#parts + 1] = step.ref
    end
    for _, layer in ipairs(view.layers) do
        parts[#parts + 1] = "L" .. layer.id
    end
    return view, table.concat(parts, "|")
end

local function sameSelection(a, b)
    return a ~= nil and b ~= nil and a.kind == b.kind and a.id == b.id
end

-- Rebuilds the rows when anything shown has changed.
function SFStylePage:refresh(force)
    local player = self:player()
    if not player then
        return
    end
    local view, key = self:read(player)
    self.view = view
    if not force and key == self.key then
        return
    end
    self.key = key

    local yScroll = self.list:getYScroll()
    self.list:clear()
    local list = self.list
    local function add(text, row)
        local item = list:addItem(text, row)
        if row.select and sameSelection(row.select, self.selected) then
            list.selected = item.itemindex
        end
        return item
    end
    list.selected = -1

    -- The chain.
    local chainSelect = { kind = "chain", id = "chain" }
    local sourceText
    if view.source == "player" and view.chainName then
        sourceText = getText("UI_SF_ChainSource_Named", view.chainName)
    elseif view.source == "player" then
        sourceText = getText("UI_SF_ChainSource_Yours")
    elseif view.source then
        sourceText = getText("UI_SF_ChainSource_Style", tr(SF.getStyle(view.source).name))
    else
        sourceText = getText("UI_SF_ChainSource_None")
    end
    add(getText("UI_SF_ChainHead", sourceText), { head = true, select = chainSelect })
    for i, step in ipairs(view.steps) do
        add(i .. "  " .. stepLabel(step), { step = step, index = i, select = chainSelect,
            isNext = view.next ~= nil and not view.next.heavy and view.next.ref == step.ref })
    end
    if #view.steps == 0 then
        add(getText("UI_SF_ChainNone"), { info = true })
    end
    local heavy = view.heavyStyle and view.heavyStyle.attacks.heavy
    if heavy then
        local names = {}
        for _, name in ipairs(heavy.combo or { heavy.move }) do
            names[#names + 1] = tostring(name)
        end
        add(getText("UI_SF_ChainHeavy", table.concat(names, " > ")), { info = true, select = chainSelect })
    end

    -- The guard and rest poses for what the main hand holds.
    for _, kind in ipairs({ "guard", "rest", "sneak" }) do
        local Name = POSE_NAMES[kind]
        local select = { kind = kind, id = view.guardKey }
        local shown = view.poses[kind]
        add(getText("UI_SF_" .. Name .. "Head", heldName(view.weapon)), { head = true, select = select })
        add(shown.pose and tr(shown.pose.name) or getText("UI_SF_" .. Name .. "None"),
            { poseKind = kind, select = select })
    end

    -- The school, on a focus only.
    if #view.layers > 0 then
        add(getText("UI_SF_SchoolHead"), { head = true })
        for _, layer in ipairs(view.layers) do
            add(tr(layer.name), { layer = layer, select = { kind = "layer", id = layer.id } })
        end
    end

    if list.selected == -1 then
        -- Nothing selected yet, or what was is gone: start on the chain.
        self.selected = chainSelect
        list.selected = 1
    end
    list:setYScroll(yScroll)
    self:updateButtons()
end

function SFStylePage:selectedRow()
    local row = self.list.items[self.list.selected]
    return row and row.item or nil
end

local BUTTONS = {
    chain = { "UI_SF_Chain", "UI_SF_ChainDefault" },
    guard = { "UI_SF_GuardPick", "UI_SF_GuardDefault" },
    rest = { "UI_SF_RestPick", "UI_SF_RestDefault" },
    sneak = { "UI_SF_SneakPick", "UI_SF_SneakDefault" },
    layer = { "UI_SF_Choose", "UI_SF_Clear" },
}

function SFStylePage:updateButtons()
    local kind = self.selected and self.selected.kind or "chain"
    local keys = BUTTONS[kind]
    self.firstButton:setTitle(getText(keys[1]))
    self.firstButton:setTooltip(getText(keys[1] .. "_tooltip"))
    self.secondButton:setTitle(getText(keys[2]))
    self.secondButton:setTooltip(getText(keys[2] .. "_tooltip"))
    local view = self.view or {}
    local id = self.selected and self.selected.id
    if kind == "chain" then
        self.firstButton:setEnable(true)
        self.secondButton:setEnable(view.defaultChain ~= nil)
    elseif POSE_NAMES[kind] then
        self.firstButton:setEnable(#SF["get" .. POSE_NAMES[kind] .. "Poses"]() > 0)
        self.secondButton:setEnable(view.poses ~= nil and view.poses[kind].picked == true)
    else
        self.firstButton:setEnable(view.chosen ~= id)
        self.secondButton:setEnable(view.chosen == id)
    end
end

-- Clicking a row selects what it stands for; rows that stand for nothing keep the selection.
function SFStylePage:onSelect(row)
    if row and row.select then
        self.selected = row.select
    else
        for i, r in ipairs(self.list.items) do
            if r.item.select and sameSelection(r.item.select, self.selected) then
                self.list.selected = i
                break
            end
        end
    end
    self:updateButtons()
end

function SFStylePage:onFirst()
    local player = self:player()
    local sel = self.selected
    if not player or not sel then
        return
    end
    local function done()
        self:refresh(true)
    end
    if sel.kind == "chain" then
        SFChainEditor.open(self.playerNum, { mode = "chain" }, done)
    elseif POSE_NAMES[sel.kind] then
        local view = self.view or {}
        SFChainEditor.open(self.playerNum, { mode = sel.kind, item = view.guardKey, itemName = heldName(view.weapon) },
            done)
    elseif sel.kind == "layer" then
        SF.chooseLayer(player, sel.id)
        done()
    end
end

function SFStylePage:onSecond()
    local player = self:player()
    local sel = self.selected
    if not player or not sel then
        return
    end
    if sel.kind == "chain" then
        local chain = SF.defaultChain(player, player:getPrimaryHandItem())
        if chain then
            SF.setChain(player, chain)
        end
    elseif POSE_NAMES[sel.kind] then
        SF["set" .. POSE_NAMES[sel.kind] .. "Pose"](player, sel.id, nil)
    elseif sel.kind == "layer" then
        SF.chooseLayer(player, nil)
    end
    self:refresh(true)
end

local function drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

-- Drawn as the list's doDrawItem (self is the list).
function SFStylePage.drawRow(list, y, item, alt)
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    local page = list.parent
    local selected = page and page.selected and row.select and sameSelection(row.select, page.selected)
    if selected and not row.head then
        list:drawSelection(0, y, list:getWidth(), item.height - 1)
    elseif row.select and list.mouseoverselected == item.index and list:isMouseOver() and
            not list:isMouseOverScrollBar() then
        list:drawMouseOverHighlight(0, y, list:getWidth(), item.height - 1)
    end
    if row.head then
        list:drawText(item.text, 6, textY, COLOR.head.r, COLOR.head.g, COLOR.head.b, 1, UIFont.Small)
        return y + item.height
    end
    if row.info then
        list:drawText(item.text, INDENT, textY, COLOR.idle.r, COLOR.idle.g, COLOR.idle.b, 1, UIFont.Small)
        return y + item.height
    end
    if row.step then
        local c = row.isNext and COLOR.active or COLOR.text
        list:drawText(item.text, INDENT, textY, c.r, c.g, c.b, 1, UIFont.Small)
        local grip = gripLabel(row.step.grip)
        local right = row.isNext and getText("UI_SF_StepNext", grip) or grip
        drawRight(list, right, textY, row.isNext and COLOR.active or COLOR.dim)
        return y + item.height
    end
    if row.poseKind then
        local view = page and page.view or {}
        local shown = view.poses and view.poses[row.poseKind] or {}
        list:drawText(item.text, INDENT, textY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
        if shown.pose then
            local status = shown.picked and getText("UI_SF_Status_Pick") or getText("UI_SF_Status_Default")
            drawRight(list, gripLabel(shown.pose.grip) .. "   " .. status, textY,
                shown.picked and COLOR.pick or COLOR.dim)
        end
        return y + item.height
    end
    if row.layer then
        local view = page and page.view or {}
        list:drawText(item.text, INDENT, textY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
        if view.chosen == row.layer.id then
            drawRight(list, getText("UI_SF_Status_Chosen"), textY, COLOR.active)
        end
        return y + item.height
    end
    return y + item.height
end

function SFStylePage:prerender()
    ISPanelJoypad.prerender(self)
    self.countdown = self.countdown - 1
    if self.countdown <= 0 then
        self.countdown = REFRESH_EVERY
        self:refresh(false)
    end
end

-- "Main hand: Katana   Off hand: empty", or "Both hands: Katana".
function SFStylePage:holdingText()
    local parts = {}
    for _, slot in ipairs(self.view and self.view.slots or {}) do
        if slot.live then
            parts[#parts + 1] = slotLabel(slot.slot) .. ": " .. heldName(slot.item)
        end
    end
    return table.concat(parts, "   ")
end

function SFStylePage:activeText()
    local parts = {}
    for _, slot in ipairs(self.view and self.view.slots or {}) do
        if slot.active then
            parts[#parts + 1] = getText("UI_SF_ActiveIn", tr(slot.active.name), slotLabel(slot.slot))
        end
    end
    if #parts == 0 then
        return getText("UI_SF_ActiveStyle_None"), false
    end
    return getText("UI_SF_ActiveStyle", table.concat(parts, ", ")), true
end

local function wrapInto(text, color, into)
    local wrapped = getTextManager():WrapText(UIFont.Small, text, WIDTH - PAD * 2)
    for line in tostring(wrapped):gmatch("[^\n]+") do
        into[#into + 1] = { text = line, color = color }
    end
    return into
end

-- The detail lines for the selection: a description (cut first when space runs out) and its state.
function SFStylePage:detailLines()
    local view = self.view or {}
    local sel = self.selected
    local row = self:selectedRow()
    local description, state = "", ""
    if not sel then
        return {}
    end
    if sel.kind == "chain" then
        if row and row.step then
            local step = row.step
            local grip = gripLabel(step.grip)
            description = getText("UI_SF_StepDetail", row.index, stepLabel(step),
                grip ~= "" and grip or getText("UI_SF_GripKeep"))
            local player = self:player()
            if step.style and player and SF.stepMove(player, step) == "" then
                state = getText("UI_SF_StepNeedsStyle", tr(SF.getStyle(step.style).name))
            end
        end
        if state == "" then
            state = getText(view.source == "player" and "UI_SF_Detail_ChainOwn" or
                (view.source and "UI_SF_Detail_ChainStyle" or "UI_SF_Detail_ChainNone"))
        end
    elseif POSE_NAMES[sel.kind] then
        local Name = POSE_NAMES[sel.kind]
        local shown = view.poses and view.poses[sel.kind] or {}
        description = shown.pose and tr(shown.pose.description) or ""
        if not shown.pose then
            state = getText("UI_SF_Detail_" .. Name .. "None", heldName(view.weapon))
        else
            state = getText(shown.picked and ("UI_SF_Detail_" .. Name .. "Pick") or
                ("UI_SF_Detail_" .. Name .. "Default"), heldName(view.weapon))
        end
    elseif sel.kind == "layer" then
        local layer = SF.getLayer(sel.id)
        description = layer and tr(layer.description) or ""
        state = getText(view.chosen == sel.id and "UI_SF_Detail_SchoolOn" or "UI_SF_Detail_SchoolOff")
    end
    local lines = description ~= "" and wrapInto(description, COLOR.dim, {}) or {}
    local stateLines = wrapInto(state, COLOR.text, {})
    while #lines > 0 and #lines + #stateLines > DETAIL_LINES do
        table.remove(lines)
    end
    for _, line in ipairs(stateLines) do
        lines[#lines + 1] = line
    end
    return lines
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
    for i, line in ipairs(self:detailLines()) do
        self:drawText(line.text, PAD, self.detailY + (i - 1) * FONT_HGT_SMALL, line.color.r, line.color.g,
            line.color.b, 1, UIFont.Small)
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

return SFStylePage
