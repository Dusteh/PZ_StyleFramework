-- Offline tests for held-item bound ability slots & animation chains in the Styles tab
-- (SF_StylePageSections.lua, SF_AbilityPicker.lua, SF_StylePage.lua, SF_StyleView.lua, SF_StylePageDetails.lua).

local function RecordingList(parent, width)
    local l = { parent = parent, width = width, calls = {}, mouseoverselected = -1, over = false, overBar = false,
        bar = false }
    function l:getWidth() return self.width end
    function l:isMouseOver() return self.over end
    function l:isMouseOverScrollBar() return self.overBar end
    function l:isVScrollBarVisible() return self.bar end
    function l:drawSelection(...) self.calls[#self.calls + 1] = { "selection", ... } end
    function l:drawMouseOverHighlight(...) self.calls[#self.calls + 1] = { "highlight", ... } end
    function l:drawText(...) self.calls[#self.calls + 1] = { "text", ... } end
    return l
end

local function hasCall(list, kind, textSubstr)
    for _, c in ipairs(list.calls) do
        if c[1] == kind and (not textSubstr or tostring(c[2]):find(textSubstr, 1, true)) then
            return true
        end
    end
    return false
end

return function(T)
    local SF, check = T.SF, T.check
    local p = T.Player(19)
    function p:isDead() return false end
    function p:isRecipeKnown() return false end

    local boltKnown = true
    SF.registerAbility({
        id = "spis_bolt",
        group = "UI_SPIS_G",
        name = "UI_SPIS_Bolt",
        description = "UI_SPIS_BoltD",
        known = function(c) return c == p and boltKnown end,
        range = 6,
        aim = function(c) return c end,
    })
    SF.registerAbility({
        id = "spis_cast_tech",
        group = "UI_SPIS_G",
        name = "UI_SPIS_CastTech",
        description = "UI_SPIS_CastTechD",
        moves = { "s1" },
        known = function(c) return c == p end,
    })

    SF.registerItemAbilitySlots("spis_provider", function(item)
        local ft = item and item.getFullType and item:getFullType()
        if ft == "SPIS.Staff" then return 3 end
        if ft == "SPIS.Focus" then return 4 end
        if ft == "SPIS.Grimoire" then return 55 end
        return 0
    end)

    local plain = T.Item("SPIS.Plain")
    local staff = T.Item("SPIS.Staff")
    local focus = T.Item("SPIS.Focus")
    local grimoire = T.Item("SPIS.Grimoire")

    local prevGetPlayer = getSpecificPlayer
    getSpecificPlayer = function() return p end

    local SFStylePage = require "StyleFramework/SF_StylePage"
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"

    local ok, err = pcall(function()
        local page = SFStylePage:new(0, 8, 19)
        page:initialise()
        page:createChildren()

        -- 1. Plain item (0 slots): no item-slot sections created or shown.
        p.primary, p.secondary = plain, nil
        page:refresh(true)
        check(page.mainButtons.itemSlot1 == nil and page.mainButtons.itemSlotPager == nil,
            "style page item slots: 0-slot item creates no item-slot widgets")

        -- 2. Small capacity (3-slot staff): 3 rows visible, rows 4-5 and pager hidden.
        p.primary = staff
        page:refresh(true)
        check(page.mainButtons.itemSlot1 ~= nil and page.mainButtons.itemSlot1.ability.visible == true
            and page.mainButtons.itemSlot3.ability.visible == true
            and page.mainButtons.itemSlot4.ability.visible == false
            and page.mainButtons.itemSlot5.ability.visible == false
            and page.mainButtons.itemSlotPager.ability.visible == false,
            "style page item slots: 3-slot staff shows 3 slot rows and hides unused rows + pager")
        check(page.headingsByKey.itemSlot1.text:find("Staff #1", 1, true) ~= nil,
            "style page item slots: row 1 heading names item and slot (" .. page.headingsByKey.itemSlot1.text .. ")")

        -- Clicking slot 1 ability button opens SF_AbilityPicker targeting (staff, 1).
        page.mainButtons.itemSlot1.ability.onclick(page)
        local ap = page.abilityPicker
        check(page.view == "abilities" and ap.targetItem == staff and ap.slot == 1
            and ap.saveButton.visible == true and ap.slotButtons[1].visible == false,
            "style page item slots: clicking slot 1 opens ability picker in item-slot mode")

        -- Select spis_bolt and save -> binds slot 1 and returns to main view.
        ap.group = "UI_SPIS_G"
        ap:refresh(true)
        for idx, row in ipairs(ap.list.items) do
            if row.item.ability and row.item.ability.id == "spis_bolt" then
                ap.list.selected = idx
                ap:onSelect(row.item)
                break
            end
        end
        ap:onSave()
        check(page.view == "main" and SF.getItemAbilitySlotId(staff, 1) == "spis_bolt",
            "style page item slots: Save binds selected ability to item slot 1 and returns to main")
        check(page.mainButtons.itemSlot1.ability.title == "T:UI_SPIS_Bolt"
            and page.mainButtons.itemSlot1.chain.visible == false,
            "style page item slots: non-technique bound ability shows name and hides chain button")

        -- Picker drawRow in item-slot mode shows item slot badge on the right.
        page:openItemAbilities(staff, 1, "UI_SPIS_G")
        local list = RecordingList(ap, 300)
        local boltItem = {
            text = "T:UI_SPIS_Bolt",
            item = { ability = SF.getAbility("spis_bolt"), group = "UI_SPIS_G",
                select = { kind = "ability", id = "spis_bolt" } },
            height = 24,
            index = 2,
        }
        ap.drawRow(list, 0, boltItem)
        check(hasCall(list, "text", "UI_SF_Abilities_InSlot 1"),
            "style page item slots: picker drawRow shows item slot badge when targeting item")

        -- Saving the same bound ability again clears slot 1.
        for idx, row in ipairs(ap.list.items) do
            if row.item.ability and row.item.ability.id == "spis_bolt" then
                ap.list.selected = idx
                ap:onSelect(row.item)
                break
            end
        end
        ap:onSave()
        check(SF.getItemAbilitySlotId(staff, 1) == nil,
            "style page item slots: Save on already-bound ability clears the item slot")

        -- 3. Technique bound to item slot 2 exposes chain button and opens SFChainEditor.
        check(SF.setItemAbilitySlot(p, staff, 2, "spis_cast_tech") == true,
            "style page item slots: bind technique to staff slot 2")
        page:refresh(false) -- non-forced refresh must detect item-slot binding via viewKey
        check(page.mainButtons.itemSlot2.ability.title == "T:UI_SPIS_CastTech"
            and page.mainButtons.itemSlot2.chain.visible == true
            and page.mainButtons.itemSlot2.chain.enabled == true
            and page.mainButtons.itemSlot2.chain.title == "UI_SF_TechniqueChain 1",
            "style page item slots: non-forced refresh updates bound technique & shows chain button")

        local openedOpts, openedCb
        local origOpen = SFChainEditor.open
        SFChainEditor.open = function(playerNum, opts, cb)
            openedOpts = { playerNum = playerNum, mode = opts.mode, ability = opts.ability }
            openedCb = cb
        end
        page.mainButtons.itemSlot2.chain.onclick(page)
        SFChainEditor.open = origOpen
        check(openedOpts ~= nil and openedOpts.mode == "technique" and openedOpts.ability == "spis_cast_tech"
            and type(openedCb) == "function",
            "style page item slots: clicking chain button opens SFChainEditor in technique mode for bound ability")

        -- Detail lines for itemTechnique selection.
        local lines = page:detailLines()
        local joined = ""
        for _, l in ipairs(lines) do joined = joined .. l.text .. "|" end
        check(joined:find("T:UI_SPIS_CastTechD", 1, true) ~= nil
            and joined:find("UI_SF_Detail_Technique", 1, true) ~= nil,
            "style page item slots: detailLines describes itemTechnique selection (" .. joined .. ")")

        -- 4. Large capacity (55-slot grimoire): paged at 5 rows/page (11 pages).
        p.primary = grimoire
        page:refresh(true)
        check(page.itemSlotPage == 1 and page.itemSlotTotalPages == 11
            and page.mainButtons.itemSlotPager.ability.visible == true
            and page.mainButtons.itemSlotPager.ability.enabled == false
            and page.mainButtons.itemSlotPager.chain.visible == true
            and page.mainButtons.itemSlotPager.chain.enabled == true,
            "style page item slots: 55-slot grimoire shows 11 pages with Prev disabled and Next enabled on page 1")

        -- Click Next -> page 2 (slots 6..10).
        page.mainButtons.itemSlotPager.chain.onclick(page)
        check(page.itemSlotPage == 2
            and page.headingsByKey.itemSlot1.text:find("Grimoire #6", 1, true) ~= nil
            and page.headingsByKey.itemSlot5.text:find("Grimoire #10", 1, true) ~= nil
            and page.mainButtons.itemSlotPager.ability.enabled == true
            and page.mainButtons.itemSlotPager.chain.enabled == true,
            "style page item slots: Next page shows slots 6-10 with Prev and Next enabled")

        -- Advance to page 11 (slots 51..55) and bind slot 55 via picker.
        page.itemSlotPage = 11
        page:updateMain()
        check(page.itemSlotPage == 11
            and page.headingsByKey.itemSlot5.text:find("Grimoire #55", 1, true) ~= nil
            and page.mainButtons.itemSlotPager.chain.enabled == false,
            "style page item slots: page 11 shows slot 55 with Next disabled")

        page.mainButtons.itemSlot5.ability.onclick(page)
        check(ap.targetItem == grimoire and ap.slot == 55,
            "style page item slots: clicking row 5 on page 11 targets grimoire slot 55")
        ap.group = "UI_SPIS_G"
        ap:refresh(true)
        for idx, row in ipairs(ap.list.items) do
            if row.item.ability and row.item.ability.id == "spis_bolt" then
                ap.list.selected = idx
                ap:onSelect(row.item)
                break
            end
        end
        ap:onSave()
        check(SF.getItemAbilitySlotId(grimoire, 55) == "spis_bolt"
            and page.mainButtons.itemSlot5.ability.title == "T:UI_SPIS_Bolt",
            "style page item slots: Save binds grimoire slot 55 and updates row 5")

        -- 5. Dual-held items & two-handed deduplication.
        p.primary, p.secondary = staff, focus -- 3 + 4 = 7 slots -> 2 pages
        page.itemSlotPage = 1
        page:refresh(true)
        check(page.itemSlotTotalPages == 2 and #page.itemSlotEntries == 7,
            "style page item slots: primary + secondary items combine slots (3 + 4 = 7, 2 pages)")
        p.primary, p.secondary = staff, staff -- same item in both hands -> deduped to 3 slots
        page:refresh(true)
        check(page.itemSlotTotalPages == 1 and #page.itemSlotEntries == 3,
            "style page item slots: two-handed same item is deduplicated to 3 slots")

        -- 6. Edge / invalid cases:
        -- 6a. Bound ability becomes unknown -> shows Unavailable, chain button hidden, openItemSlotTechnique no-op.
        p.primary, p.secondary = staff, nil
        SF.setItemAbilitySlot(p, staff, 1, "spis_bolt")
        boltKnown = false
        page:refresh(true)
        check(page.mainButtons.itemSlot1.ability.title == "UI_SF_Abilities_Unavailable"
            and page.mainButtons.itemSlot1.chain.visible == false,
            "style page item slots: unknown bound ability shows Unavailable and hides chain button")
        local openedUnknown = false
        origOpen = SFChainEditor.open
        SFChainEditor.open = function() openedUnknown = true end
        page:openItemSlotTechnique(staff, 1)
        SFChainEditor.open = origOpen
        check(not openedUnknown,
            "style page item slots: openItemSlotTechnique is a no-op for unknown/non-technique ability")
        boltKnown = true

        -- 6b. onSave with 0-slot item or out-of-range slot safely returns to main without binding.
        page:openItemAbilities(plain, 1, "UI_SPIS_G")
        ap:onSave()
        check(page.view == "main" and SF.getItemAbilitySlotId(plain, 1) == nil,
            "style page item slots: Save on 0-slot item fails safely and returns to main")

        -- 6c. Unequipping hides all item-slot rows and pager.
        p.primary, p.secondary = nil, nil
        page:refresh(true)
        check(page.mainButtons.itemSlot1.ability.visible == false
            and page.mainButtons.itemSlotPager.ability.visible == false
            and page.itemSlotPage == 1,
            "style page item slots: unequipping hides all item-slot rows and resets page")
    end)

    getSpecificPlayer = prevGetPlayer
    if not ok then
        error(err, 0)
    end
end
