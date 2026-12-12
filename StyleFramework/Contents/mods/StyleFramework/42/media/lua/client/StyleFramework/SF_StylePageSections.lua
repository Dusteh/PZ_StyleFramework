-- The Styles page's sections (SF_StylePage.lua requires this module): building each section's heading and its two
-- buttons, adding the pickers as hidden sub-views, and updateMain, which the page installs as its method. Returns a
-- table of functions; loading it only defines them (it needs nothing from the page: the page passes itself and its
-- class in).
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_API"
local SFStyleView = require "StyleFramework/SF_StyleView"
local Common = require "StyleFramework/SF_StylePageCommon"
local SFProgressionView = require "StyleFramework/SF_ProgressionView"

local FONT_HGT_SMALL, PAD, WIDTH = Common.FONT_HGT_SMALL, Common.PAD, Common.WIDTH
local BUTTON_HGT, DETAIL_LINES, setJoypadRows = Common.BUTTON_HGT, Common.DETAIL_LINES, Common.setJoypadRows
local POSE_NAMES, tr, chainButtonLabel = SFStyleView.POSE_NAMES, SFStyleView.tr, SFStyleView.chainButtonLabel
local heldName = SFStyleView.heldName

local ITEM_SLOTS_PER_PAGE = 5

local Sections = {}
Sections.ITEM_SLOTS_PER_PAGE = ITEM_SLOTS_PER_PAGE

-- The fixed sections in order: key, heading text key, and the page methods its ability and chain buttons call.
local FIXED = {
    { "attack", "UI_SF_Sec_Attack", "onAttackAbility", "onAttackChain" },
    { "guard", "UI_SF_Sec_Guard", "onGuardAbility", "onGuardChain" },
    { "sneak", "UI_SF_Sec_Sneak", "onSneakAbility", "onSneakChain" },
    { "aim", "UI_SF_Sec_Aim", "onAimAbility", "onAimChain" },
    { "rest", "UI_SF_Sec_Rest", "onRestAbility", "onRestChain" },
    { "walk", "UI_SF_Sec_Walk", "onWalkAbility", "onWalkChain" },
    { "sneakWalk", "UI_SF_Sec_SneakWalk", "onSneakWalkAbility", "onSneakWalkChain" },
}
-- Sections with only a pose to pick: two in a row share a line.
local HALF = { aim = true, rest = true, walk = true, sneakWalk = true }

-- One section at y: its heading, then its ability and chain buttons side by side (an ability slot has no second click,
-- so no chain button: what an ability plays isn't picked here). Returns the next section's y.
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
    local c
    if clicks[2] then
        c = ISButton:new(PAD * 2 + buttonW, by, buttonW, BUTTON_HGT, "", page, clicks[2])
        c:initialise()
        page:addChild(c)
    end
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
            { function(target) target:openAbilities(slot) end }, y)
    end
    y = addSection(page, "progression", getText("UI_SF_Sec_Progress"), { class.openProgression }, y)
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

-- A pose section: its pick (guard and sneak) and its pose (aim and the walks only with something to pose: posable);
-- returns the row's visibility.
local function updatePose(b, view, kind, posable)
    local shown = view.poses and view.poses[kind] or {}
    local showLeft = false
    local showRight = true
    if kind == "guard" then
        showLeft = updatePick(b.guard.ability, view.guardActive, view.blocks)
    elseif kind == "sneak" then
        showLeft = updatePick(b.sneak.ability, view.sneakActive, view.sneaks)
    elseif kind ~= "rest" then
        showRight = posable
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
    return key, { left = true, right = false }
end

-- The way to the progress view: shown once a progression track concerns the player.
local function updateProgression(b, player)
    b.progression.ability:setTitle(getText("UI_SF_Progress_Open"))
    b.progression.ability:setEnable(true)
    b.progression.ability:setTooltip(getText("UI_SF_Progress_Open_tooltip"))
    return { left = #SFProgressionView.tracksFor(player) > 0, right = false }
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

-- The section's heading and buttons shown or hidden; the heading at x, y.
local function showSection(page, key, vis, main, x, y)
    local head, pair = page.headingsByKey[key], page.mainButtons[key]
    if head then
        head.hidden = not (vis.left or vis.right)
        head.x, head.y = x, y
    end
    pair.ability:setVisible(main and vis.left)
    if pair.chain then
        pair.chain:setVisible(main and vis.right)
    end
end

-- Pack visible rows cleanly with no dead gaps or disabled placeholder buttons. Returns where they end and the
-- joypad rows.
local function packSections(page, rowVis, main)
    local b = page.mainButtons
    local y = page.headerH
    local joyRows = {}
    local halfW = math.floor((WIDTH - PAD * 3) / 2)
    local shown = {}
    for _, key in ipairs(page.sectionOrder or {}) do
        local vis = rowVis[key] or { left = true, right = true }
        if vis.left or vis.right then
            shown[#shown + 1] = { key = key, vis = vis }
        else
            showSection(page, key, vis, main, PAD, y)
        end
    end
    local i = 1
    while i <= #shown do
        local first, second = shown[i], shown[i + 1]
        local by = y + FONT_HGT_SMALL + 4
        showSection(page, first.key, first.vis, main, PAD, y)
        if second and HALF[first.key] and HALF[second.key] then
            showSection(page, second.key, second.vis, main, PAD * 2 + halfW, y)
            placeBtn(b[first.key].chain, PAD, by, halfW)
            placeBtn(b[second.key].chain, PAD * 2 + halfW, by, halfW)
            joyRows[#joyRows + 1] = { b[first.key].chain, b[second.key].chain }
            i = i + 2
        else
            joyRows[#joyRows + 1] = placeRow(b[first.key], first.vis, by)
            i = i + 1
        end
        y = by + BUTTON_HGT + PAD
    end
    return y, joyRows
end

-- Held items (primary, then distinct secondary) and empty primary hand that expose bound ability slots (1..55).
local function heldItemSlotEntries(player, loadout)
    if not player or not loadout or not SF.getItemAbilitySlotCount then
        return {}
    end
    local entries, seen = {}, {}
    if SF.ACTIVE_ABILITY_TARGET and SF.getItemAbilitySlotCount(SF.ACTIVE_ABILITY_TARGET, player) > 0 then
        local keyName = SF.cycleAbilityKeyName and SF.cycleAbilityKeyName() or ""
        local label = getText("UI_SF_ActiveAbility") .. (keyName ~= "" and " [" .. keyName .. "]" or "")
        return {
            { item = SF.ACTIVE_ABILITY_TARGET, slot = 1, count = 1, name = label, isActive = true },
        }
    end
    for _, item in ipairs({ loadout.primary or false, loadout.secondary or false }) do
        if item and not seen[item] then
            seen[item] = true
            local count = SF.getItemAbilitySlotCount(item, player)
            if count > 0 then
                local name = heldName(item)
                for slot = 1, count do
                    entries[#entries + 1] = { item = item, slot = slot, count = count, name = name }
                end
            end
        end
    end
    if not loadout.primary and SF.EMPTY_HAND_ITEM then
        local count = SF.getItemAbilitySlotCount(SF.EMPTY_HAND_ITEM, player)
        if count > 0 then
            local name = getText("UI_SF_EmptyHands")
            for slot = 1, count do
                entries[#entries + 1] = { item = SF.EMPTY_HAND_ITEM, slot = slot, count = count, name = name }
            end
        end
    end
    return entries
end

-- Lazily adds the paged item-slot rows and prev/next pager below the hotkey sections on first use.
local function ensureItemSlotSections(page)
    if page.itemSlotSectionsCreated then
        return
    end
    page.itemSlotSectionsCreated = true
    page.itemSlotPage = page.itemSlotPage or 1
    page.itemSlotRowEntries = {}
    local y = page.headerH + (page.mainHeight or 0)
    for row = 1, ITEM_SLOTS_PER_PAGE do
        y = addSection(page, "itemSlot" .. row, "", {
            function(target)
                local entry = target.itemSlotRowEntries and target.itemSlotRowEntries[row]
                if entry then
                    target:openItemAbilities(entry.item, entry.slot)
                end
            end,
        }, y)
    end
    addSection(page, "itemSlotPager", "", {
        function(target)
            if (target.itemSlotPage or 1) > 1 then
                target.itemSlotPage = target.itemSlotPage - 1
                target:updateMain()
            end
        end,
        function(target)
            if (target.itemSlotPage or 1) < (target.itemSlotTotalPages or 1) then
                target.itemSlotPage = (target.itemSlotPage or 1) + 1
                target:updateMain()
            end
        end,
    }, y)
end

-- Updates the paged item-bound ability slot rows and pager controls into rowVis.
local function updateItemSlots(page, player, loadout, rowVis)
    local entries = heldItemSlotEntries(player, loadout)
    if #entries == 0 then
        page.itemSlotEntries = {}
        page.itemSlotTotalPages = 1
        page.itemSlotPage = 1
        if page.itemSlotSectionsCreated then
            page.itemSlotRowEntries = {}
            for row = 1, ITEM_SLOTS_PER_PAGE do
                rowVis["itemSlot" .. row] = { left = false, right = false }
            end
            rowVis.itemSlotPager = { left = false, right = false }
        end
        return
    end
    ensureItemSlotSections(page)
    local b = page.mainButtons
    local total = #entries
    local totalPages = math.max(1, math.ceil(total / ITEM_SLOTS_PER_PAGE))
    local curPage = math.max(1, math.min(page.itemSlotPage or 1, totalPages))
    page.itemSlotPage = curPage
    page.itemSlotTotalPages = totalPages
    page.itemSlotEntries = entries
    page.itemSlotRowEntries = {}
    local startIdx = (curPage - 1) * ITEM_SLOTS_PER_PAGE + 1
    for row = 1, ITEM_SLOTS_PER_PAGE do
        local key = "itemSlot" .. row
        local entry = entries[startIdx + row - 1]
        page.itemSlotRowEntries[row] = entry
        if entry then
            local id = SF.getItemAbilitySlotId(entry.item, entry.slot, player)
            local ability = player and SF.getItemAbilitySlot(player, entry.item, entry.slot)
            local what = ability and tr(ability.name)
                or (id and getText("UI_SF_Abilities_Unavailable") or getText("UI_SF_Abilities_Empty"))
            local head = page.headingsByKey[key]
            if head then
                local slotLabel = entry.isActive and entry.name or (entry.name .. " #" .. entry.slot)
                head.text = getText("UI_SF_Sec_ItemSlot", slotLabel, what)
            end
            b[key].ability:setTitle(what)
            b[key].ability:setEnable(true)
            b[key].ability:setTooltip(getText("UI_SF_ItemSlotPick_tooltip"))
            rowVis[key] = { left = true, right = false }
        else
            rowVis[key] = { left = false, right = false }
        end
    end
    if totalPages > 1 then
        local head = page.headingsByKey.itemSlotPager
        if head then
            head.text = getText("UI_SF_ItemSlot_Page", curPage, totalPages)
        end
        b.itemSlotPager.ability:setTitle(getText("UI_SF_PagePrev"))
        b.itemSlotPager.ability:setEnable(curPage > 1)
        b.itemSlotPager.ability:setTooltip(getText("UI_SF_PagePrev_tooltip"))
        b.itemSlotPager.chain:setTitle(getText("UI_SF_PageNext"))
        b.itemSlotPager.chain:setEnable(curPage < totalPages)
        b.itemSlotPager.chain:setTooltip(getText("UI_SF_PageNext_tooltip"))
        rowVis.itemSlotPager = { left = true, right = true }
    else
        rowVis.itemSlotPager = { left = false, right = false }
    end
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
    local posable = SF.isMeleeWeapon(view.weapon) == true or (view.hold ~= nil and SF.isPoseHold(view.hold))
    for kind in pairs(POSE_NAMES) do
        rowVis[kind] = updatePose(b, view, kind, posable)
    end
    local player = self:player()
    for slot = 1, SF.ABILITY_SLOTS do
        local key, vis = updateHotkey(self, player, slot)
        rowVis[key] = vis
    end
    rowVis.progression = updateProgression(b, player)
    updateItemSlots(self, player, view.loadout, rowVis)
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
