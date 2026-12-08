-- The Styles page's sections (SF_StylePage.lua requires this module): building each section's heading and its two
-- buttons, adding the pickers as hidden sub-views, and updateMain, which the page installs as its method. Returns a
-- table of functions; loading it only defines them (it needs nothing from the page: the page passes itself and its
-- class in).
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"
local SFStyleView = require "StyleFramework/SF_StyleView"
local Common = require "StyleFramework/SF_StylePageCommon"

local FONT_HGT_SMALL, PAD, WIDTH = Common.FONT_HGT_SMALL, Common.PAD, Common.WIDTH
local BUTTON_HGT, DETAIL_LINES, setJoypadRows = Common.BUTTON_HGT, Common.DETAIL_LINES, Common.setJoypadRows
local POSE_NAMES, tr, chainButtonLabel = SFStyleView.POSE_NAMES, SFStyleView.tr, SFStyleView.chainButtonLabel

local Sections = {}

-- The fixed sections in order: key, heading text key, and the page methods its ability and chain buttons call.
local FIXED = {
    { "attack", "UI_SF_Sec_Attack", "onAttackAbility", "onAttackChain" },
    { "aim", "UI_SF_Sec_Aim", "onAimAbility", "onAimChain" },
    { "guard", "UI_SF_Sec_Guard", "onGuardAbility", "onGuardChain" },
    { "sneak", "UI_SF_Sec_Sneak", "onSneakAbility", "onSneakChain" },
    { "rest", "UI_SF_Sec_Rest", "onRestAbility", "onRestChain" },
}

-- One section at y: its heading, then its ability and chain buttons side by side. Returns the next section's y.
local function addSection(page, key, headText, clicks, y)
    local buttonW = math.floor((WIDTH - PAD * 3) / 2)
    local h = { y = y, text = headText, hidden = false }
    page.headings[#page.headings + 1] = h
    page.headingsByKey[key] = h
    page.sectionOrder[#page.sectionOrder + 1] = key
    local by = y + FONT_HGT_SMALL + 4
    local a = ISButton:new(PAD, by, buttonW, BUTTON_HGT, "", page, clicks[1])
    a:initialise()
    page:addChild(a)
    local c = ISButton:new(PAD * 2 + buttonW, by, buttonW, BUTTON_HGT, "", page, clicks[2])
    c:initialise()
    page:addChild(c)
    page.mainButtons[key] = { ability = a, chain = c }
    return by + BUTTON_HGT + PAD
end

-- Every section (the fixed ones, then one per hotkey slot) below the header; returns where they end.
function Sections.addSections(page, class)
    local y = page.headerH
    for _, s in ipairs(FIXED) do
        y = addSection(page, s[1], getText(s[2]), { class[s[3]], class[s[4]] }, y)
    end
    for slot = 1, SF.ABILITY_SLOTS do
        y = addSection(page, "hk" .. slot, getText("UI_SF_Sec_HK", "SF HK " .. slot, getText("UI_SF_Abilities_Empty")),
            { function(target) target:openAbilities(slot) end, function(target) target:openTechnique(slot) end }, y)
    end
    return y
end

-- A picker sub-view below the header, hidden until opened.
function Sections.addPicker(page, class)
    local picker = class:new(PAD, page.headerH, page)
    picker:initialise()
    picker:createChildren()
    page:addChild(picker)
    picker:setVisible(false)
    return picker
end

-- The school (attack ability) and chain buttons; returns the row's visibility.
local function updateAttack(b, view)
    local hasLayers = #(view.layers or {}) > 0
    local chosenLayer = view.chosen and SF.getLayer(view.chosen)
    b.attack.ability:setTitle(chosenLayer and tr(chosenLayer.name) or getText("UI_SF_SchoolPick"))
    b.attack.ability:setEnable(hasLayers)
    b.attack.ability:setTooltip(getText("UI_SF_SchoolPick_tooltip"))
    b.attack.chain:setTitle(chainButtonLabel(view))
    b.attack.chain:setEnable(true)
    b.attack.chain:setTooltip(getText("UI_SF_Chain_tooltip"))
    return { left = hasLayers, right = true }
end

-- The guard's block pick or the sneak's ability pick: shown when there's any to pick.
local function updatePick(button, active, choices)
    local showLeft = #(choices or {}) > 0
    button:setTitle(active and tr(active.name) or getText("UI_SF_None"))
    button:setEnable(showLeft)
    button:setTooltip(getText("UI_SF_BlockPick_tooltip"))
    return showLeft
end

-- A pose section (aim, guard, sneak, rest): its pick (guard and sneak) and its pose; returns the row's visibility.
local function updatePose(b, view, kind, aimable)
    local shown = view.poses and view.poses[kind] or {}
    local showLeft = false
    local showRight = true
    if kind == "guard" then
        showLeft = updatePick(b.guard.ability, view.guardActive, view.blocks)
    elseif kind == "sneak" then
        showLeft = updatePick(b.sneak.ability, view.sneakActive, view.sneaks)
    elseif kind == "aim" then
        showRight = aimable
    end
    b[kind].chain:setTitle(shown.pose and tr(shown.pose.name) or getText("UI_SF_" .. POSE_NAMES[kind] .. "None"))
    b[kind].chain:setEnable(showRight)
    b[kind].chain:setTooltip(getText("UI_SF_" .. POSE_NAMES[kind] .. "Pick_tooltip"))
    return { left = showLeft, right = showRight }
end

-- A hotkey section's heading: its key's name (or SF HK n) and what's in the slot.
local function hotkeyHeading(page, key, slot, what)
    local hkHead = page.headingsByKey and page.headingsByKey[key]
    if hkHead then
        local keyName = SF.abilitySlotKeyName and SF.abilitySlotKeyName(slot) or ""
        local label = keyName ~= "" and ("[" .. keyName .. "]") or ("SF HK " .. slot)
        hkHead.text = getText("UI_SF_Sec_HK", label, what)
    end
end

-- A hotkey's chain button: the technique's chain, or a disabled placeholder. Returns whether it's a technique.
local function updateTechnique(button, player, ability)
    local hasTech = ability ~= nil and ability.technique == true
    if hasTech then
        local chain = SF.getTechniqueChain(player, ability.id)
        button:setTitle(getText("UI_SF_TechniqueChain", chain and #chain or 0))
        button:setEnable(true)
        button:setTooltip(getText("UI_SF_TechniqueChain_tooltip"))
    else
        button:setTitle(getText("UI_SF_None"))
        button:setEnable(false)
        button:setTooltip(getText("UI_SF_Placeholder_tooltip"))
    end
    return hasTech
end

-- A hotkey slot's section; returns its key and the row's visibility.
local function updateHotkey(page, player, slot)
    local b = page.mainButtons
    local key = "hk" .. slot
    local id = player and SF.getAbilitySlotId(player, slot)
    local ability = player and SF.getAbilitySlot(player, slot)
    local what = ability and tr(ability.name)
        or (id and getText("UI_SF_Abilities_Unavailable") or getText("UI_SF_Abilities_Empty"))
    hotkeyHeading(page, key, slot, what)
    b[key].ability:setTitle(what)
    b[key].ability:setEnable(true)
    b[key].ability:setTooltip(getText("UI_SF_AbilityPick_tooltip"))
    local hasTech = updateTechnique(b[key].chain, player, ability)
    return key, { left = true, right = hasTech }
end

local function placeBtn(btn, x, by, w)
    if btn.setX then btn:setX(x) else btn.x = x end
    if btn.setY then btn:setY(by) else btn.y = by end
    if btn.setWidth then btn:setWidth(w) else btn.width = w end
end

-- A shown section's buttons at by: both halves, or the one shown at full width. Returns its joypad row.
local function placeRow(pair, vis, by)
    local fullW = WIDTH - PAD * 2
    local halfW = math.floor((WIDTH - PAD * 3) / 2)
    if vis.left and vis.right then
        placeBtn(pair.ability, PAD, by, halfW)
        placeBtn(pair.chain, PAD * 2 + halfW, by, halfW)
        return { pair.ability, pair.chain }
    elseif vis.left then
        placeBtn(pair.ability, PAD, by, fullW)
        return { pair.ability }
    end
    placeBtn(pair.chain, PAD, by, fullW)
    return { pair.chain }
end

-- Pack visible rows cleanly with no dead gaps or disabled placeholder buttons. Returns where they end and the
-- joypad rows.
local function packSections(page, rowVis, main)
    local b = page.mainButtons
    local y = page.headerH
    local joyRows = {}
    for _, key in ipairs(page.sectionOrder or {}) do
        local vis = rowVis[key] or { left = true, right = true }
        local head = page.headingsByKey[key]
        local pair = b[key]
        local any = vis.left or vis.right
        if head then
            head.hidden = not any
            head.y = y
        end
        if any then
            local by = y + FONT_HGT_SMALL + 4
            joyRows[#joyRows + 1] = placeRow(pair, vis, by)
            pair.ability:setVisible(main and vis.left)
            pair.chain:setVisible(main and vis.right)
            y = by + BUTTON_HGT + PAD
        else
            pair.ability:setVisible(false)
            pair.chain:setVisible(false)
        end
    end
    return y, joyRows
end

-- The section buttons' titles, enablement, and dynamic visibility/layout (hides unused left/right buttons and
-- collapses sections with nothing to pick, like School when not holding a focus or Aiming Stance with no melee weapon).
-- The page's updateMain method.
function Sections.updateMain(self)
    local view = self.viewData or {}
    local b = self.mainButtons
    local main = self.view == "main"
    local rowVis = {}
    rowVis.attack = updateAttack(b, view)
    local hasMelee = SF.isMeleeWeapon and SF.isMeleeWeapon(view.weapon) == true
    local hasAimPoses = SF.getAimPoses and #(SF.getAimPoses()) > 0
    for _, kind in ipairs({ "aim", "guard", "sneak", "rest" }) do
        rowVis[kind] = updatePose(b, view, kind, hasMelee and hasAimPoses)
    end
    local player = self:player()
    for slot = 1, SF.ABILITY_SLOTS do
        local key, vis = updateHotkey(self, player, slot)
        rowVis[key] = vis
    end
    local y, joyRows = packSections(self, rowVis, main)
    setJoypadRows(self, joyRows)
    self.mainHeight = y - self.headerH
    if main then
        self.detailY = y + PAD
        self.fullHeight = self.detailY + FONT_HGT_SMALL * DETAIL_LINES + PAD
        self:setHeight(self.fullHeight)
    end
end

return Sections
