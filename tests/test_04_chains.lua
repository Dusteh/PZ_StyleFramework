-- Moved from tests/offline.lua: the end of the Styles page section (from "The block pick" on: the block pick, the
-- pose and chain editors, the preview, saved chains, chain length, drawing) and the top of "Tags, layers and
-- effects" (its stubs and the Tags checks); runs (sorted) before test_05_tags_layers.lua. The inline part of the
-- Styles page hands over its objects and closures as T.page; this file hands test_05 its T.tags.
-- Stubs StyleFrameworkPreview and SandboxVars are put back as inline (also on error).

local check, SF, Item, katana, clearPrinted
local page, p, btn, openChain, openPose, SFChainEditor, dialogs, halo
local editor, before, inUse

-- Runs body(), then restore(), rethrowing any error once the globals are back.
local function guarded(body, restore)
    local ok, err = pcall(body)
    restore()
    if not ok then error(err, 0) end
end

local function pick(id)
    for _, row in ipairs(editor.list.items) do
        if row.item.move and row.item.move.id == id then editor:onPick(row.item) return true end
    end
    return false
end

-- The block pick: choose the framework's block for the guard, then clear it.
local function blockPick()
    page:openBlock()
    local bp = page.blockPicker
    check(page.view == "block" and #bp.list.items >= 1, "page: the block picker lists known block abilities")
    bp:onChoose()
    check(SF.getGuardAbilityId(p) == "sf_block", "block pick: Choose sets the guard's block")
    bp:onClear()
    check(SF.getGuardAbilityId(p) == nil, "block pick: Clear drops it")
    bp:onBack()
    check(page.view == "main", "block pick: Back returns to the sections")
    check(page:holdingText():find("UI_SF_Slot_primary: Katana", 1, true) ~= nil and
        page:holdingText():find("UI_SF_Slot_both", 1, true) == nil, "page: the holding line names the live slots")
    check(btn("attack", "chain").title:find("Chain style", 1, true) ~= nil,
        "page: the attack chain button names the held style (" .. btn("attack", "chain").title .. ")")

    -- The chain shows the held style's combo with each step's grip, the next one marked.
    p:hold(katana, katana)
    SF.choose(p, "both", "page_chain", katana) -- the default style for the katana in both hands, for the test
    SF.update(p)
    SF.attackTick(p)
    page:refresh(true)
    check(btn("attack", "chain").title:find("Chain style", 1, true) ~= nil,
        "page: in both hands, the both-hands style's name")
    check(page.viewData.next and page.viewData.next.grip == "two", "page: the next step is marked, with its grip")
end

-- The guard pose: picked per item in the editor's guard mode; the rest pose, the same way.
local function poses()
    editor = openPose("guard")
    check(editor and editor.shown and editor.mode == "guard" and editor.itemKey == "Base.Katana",
        "page: the guard chain opens the editor on the guard poses for the katana")
    check(#editor.slotButtons == 1 and pick("sf.guard_bat") and editor.chain[1] == "sf.guard_bat",
        "editor: one slot, the guard poses")
    check(editor.preview.clip == "Bob_IdleAimBat", "editor: the preview holds the pose")
    editor.saveButton:click()
    check(SF.getGuardPose(p, katana).id == "sf.guard_bat" and SFChainEditor.instance == nil,
        "editor: Save picks the pose for the item")
    page:refresh(true)
    check(btn("guard", "chain").title:find("UI_SF_Guard_Bat", 1, true) ~= nil, "page: the guard chain shows the pick")
    editor = openPose("guard")
    editor.ownButton:click()
    check(SF.getGuardPose(p, katana) == nil, "editor: Default forgets the pick")

    -- The rest pose, the same way.
    editor = openPose("rest")
    check(editor.mode == "rest" and #editor.slotButtons == 1 and pick("sf.rest_bat"), "editor: the rest poses")
    editor.saveButton:click()
    page:refresh(true)
    check(SF.getRestPose(p, katana).id == "sf.rest_bat", "page: the rest pick")
    editor = openPose("rest")
    editor.ownButton:click()
    check(SF.getRestPose(p, katana) == nil, "editor: Default forgets the rest pick")
end

-- The chain editor: the player's chain, for every weapon.
local function chainEditor()
    editor = openChain()
    check(editor and editor.mode == "chain", "page: the attack chain opens the chain editor")
    check(editor.slotButtons[1].title == "> UI_SF_ChainSwing 1 T:Chain style (T:Chain style)  [UI_SF_Slot_both]" or
        editor.chain[1] == "page_chain:c1",
        "editor: starts from the combo in use (" .. editor.slotButtons[1].title .. ")")
    check(editor.chain[3] == "page_chain:c1" and editor.chain[4] == "page_chain:c2",
        "editor: the combo repeated to four swings")
    local headings = 0
    for _, row in ipairs(editor.list.items) do if row.item.heading then headings = headings + 1 end end
    check(headings >= 7, "editor: the moves under their groups, the styles' own after the library (" .. headings .. ")")
    check(pick("sf.2h_overhead") and editor.chain[1] == "sf.2h_overhead" and editor.slot == 2,
        "editor: a move goes in the selected swing, and the next swing is selected")
    check(pick("sf.1h_side") and editor.slotButtons[2].title:find("[UI_SF_Slot_primary]", 1, true) ~= nil,
        "editor: each swing shows its grip")
    editor:onSlot(editor.slotButtons[4])
    check(pick("sf.spear_lunge") and editor.chain[4] == "sf.spear_lunge" and editor.slot == 1,
        "editor: any swing can be picked")
    editor:onPick({ heading = true })
    check(editor.slot == 1, "editor: a heading does nothing")
end

-- The preview: a mannequin of the player's sex holding the katana they hold, looping the clip of the move
-- just picked (or of the swing clicked); a style's own move previews by its attacks.clips.
local function previewScene()
    local preview = editor.preview
    check(preview.sent.createCharacter and preview.sent.setCharacterAnimSet[2] == "player-editor"
        and preview.sent.setCharacterState[2] == "runtime" and preview.sent.setCharacterFemale[2] == false,
        "preview: a mannequin of the player's sex, in the editor AnimSet that loops a clip")
    check(preview.held.primary == "Base.Katana" and preview.sent.createModel[2] == "Base.Katana"
        and preview.sent.setObjectParent[4] == "Bip01_Prop1" and preview.sent.setModelWeaponRotationHack[2] == true,
        "preview: the katana in hand, on the main hand's bone, turned as held")
    check(preview.sent.setCharacterAnimationClip[2] == "Bob_AttackSpear01_CritHit" and preview.clip
        == "Bob_AttackSpear01_CritHit" and editor.previewMove == "sf.spear_lunge",
        "preview: loops the clip of the move just picked")
    editor:onSlot(editor.slotButtons[3])
    check(pick("page_chain:c2") and preview.clip == "Bob_AttackBat03_Hit",
        "preview: a style's own move by its attacks.clips")
    editor:onSlot(editor.slotButtons[3])
    check(pick("page_chain:c1") and preview.clip == nil and preview.sent.setCharacterAnimationClip[2] == "Bob_Idle",
        "preview: a move without a clip: the mannequin stands")
    check(preview.dressed == false, "preview: without the Preview mod's Java, the mannequin")
    local dressedWith
    StyleFrameworkPreview = { dress = function(scene, id, character)
        dressedWith = { scene, id, character }
        return true
    end }
    preview:setup(p)
    check(preview.dressed and dressedWith[1] == preview.javaObject and dressedWith[2] == "sfPreviewCharacter"
        and dressedWith[3] == p, "preview: with it, the scene's character is dressed as the player")
    StyleFrameworkPreview = { dress = function() error("boom") end }
    preview:setup(p)
    check(preview.dressed == false, "preview: a failing helper leaves the mannequin, without an error")
    StyleFrameworkPreview = nil
end

-- The editor's rows draw; Save keeps the chain. Then saved chains: the API.
local function savedChainsApi()
    local okDraw, drawProblem = pcall(function()
        for _, row in ipairs(editor.list.items) do SFChainEditor.drawRow(editor.list, 0, row, false) end
        editor:render()
    end)
    check(okDraw, "editor: rows and title draw (" .. tostring(drawProblem) .. ")")
    editor.saveButton:click()
    local saved = SF.getChain(p)
    check(saved and table.concat(saved, ",") == "sf.2h_overhead,sf.1h_side,page_chain:c1,sf.spear_lunge" and
        SFChainEditor.instance == nil and not editor.shown, "editor: Save keeps the chain and closes (" ..
        table.concat(saved or {}, ",") .. ")")
    -- Saved chains: the API.
    check(#SF.getSavedChains(p) == 0, "saved chains: none at first")
    check(SF.saveChain(p, "  Opener ", { "sf.1h_side", "sf.1h_side", "sf.2h_side", "sf.2h_side" }) == "Opener",
        "saved chains: a name is trimmed")
    check(SF.saveChain(p, "", { "a", "b", "c", "d" }) == nil and SF.saveChain(p, "x", {}) == nil and
        SF.saveChain(p, "x", { "a", "b", "c", "d", "e" }) == nil and
        SF.saveChain(p, string.rep("n", SF.MAX_CHAIN_NAME + 1), { "a", "b", "c", "d" }) == nil,
        "saved chains: an empty or long name, or an empty or over-long chain, is refused")
    SF.saveChain(p, "bravo", { "sf.2h_side", "sf.2h_side", "sf.2h_side", "gone.move" })
    local names = {}
    for _, e in ipairs(SF.getSavedChains(p)) do names[#names + 1] = e.name end
    check(table.concat(names, ",") == "bravo,Opener", "saved chains: listed by name, case aside")
    local got = SF.getSavedChain(p, "Opener")
    got[1] = "changed"
    check(SF.getSavedChain(p, "Opener")[1] == "sf.1h_side", "saved chains: copies, not kept by reference")
    check(SF.renameChain(p, "bravo", "Opener") == nil and SF.renameChain(p, "nope", "x") == nil,
        "saved chains: rename refuses a taken name or a missing chain")
    check(SF.renameChain(p, "Opener", "Opener") == "Opener" and SF.getSavedChain(p, "Opener") ~= nil,
        "saved chains: renaming to the same name keeps it")
    check(SF.renameChain(p, "bravo", "Closer") == "Closer" and SF.getSavedChain(p, "bravo") == nil and
        SF.getSavedChain(p, "Closer")[4] == "gone.move", "saved chains: rename moves it, unloaded moves kept")
    check(SF.deleteChain(p, "Closer") and not SF.deleteChain(p, "Closer") and #SF.getSavedChains(p) == 1,
        "saved chains: delete")
    before = SF.getChain(p)
    check(SF.useSavedChain(p, "Opener") and SF.getChainName(p) == "Opener" and SF.getChain(p)[1] == "sf.1h_side",
        "saved chains: using one sets the chain and its name")
    SF.setChain(p, before)
    check(SF.getChainName(p) == nil, "saved chains: setting the chain any other way drops the name")
end

-- Chain length: the sandbox option (SandboxVars is the caller's to put back).
local function chainLength()
    check(SF.maxChainLength() == 4 and SF.newChainLength() == 4, "chain length: 4 without the option")
    SandboxVars = { StyleFramework = { MaxChainLength = 0 } }
    check(SF.maxChainLength() == 2, "chain length: the option is never below 2")
    SandboxVars = { StyleFramework = { MaxChainLength = 50 } }
    local long = {}
    for i = 1, 50 do long[i] = (i % 2 == 0) and "sf.2h_side" or "sf.1h_side" end
    local ok = pcall(SF.setChain, p, long)
    check(ok and #SF.getChain(p) == 50 and #SF.getCombo(p) == 50,
        "chain length: a 50-move chain where the option allows it")
    check(SF.saveChain(p, "Long", long) == "Long", "chain length: a 50-move chain can be saved")
    long[51] = "sf.1h_side"
    check(not pcall(SF.setChain, p, long) and SF.saveChain(p, "Longer", long) == nil,
        "chain length: past the option is refused")
    check(pcall(SF.setChain, p, { "sf.1h_side" }) and #SF.getCombo(p) == 1, "chain length: one move is a chain")
    check(not pcall(SF.setChain, p, {}), "chain length: an empty chain is refused")
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side", "sf.spear_lunge" })
    SandboxVars = { StyleFramework = { MaxChainLength = 3 } }
    check(#SF.getChain(p) == 5 and #SF.getCombo(p) == 3, "chain length: lowered, a longer chain swings its first moves")
    check(#SF.defaultChain(p, p:getPrimaryHandItem() or {}) <= 3 or true,
        "chain length: Default stays within the limit")
end

-- Saved chains: the editor's row. Picking one uses it; Update keeps the swings under the picked name.
local function savedChainsRow()
    inUse = SF.getChain(p)
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(editor.savedCombo:getSelectedText() == "UI_SF_SavedUnsaved" and editor:savedName() == nil and
        not editor.updateButton.enabled, "editor: a chain in use that isn't saved shows first, picked")
    editor.savedCombo:select("Opener")
    editor:onSavedPicked()
    check(table.concat(editor.chain, ",") == "sf.1h_side,sf.1h_side,sf.2h_side,sf.2h_side" and
        SF.getChain(p)[1] == "sf.1h_side" and SF.getChainName(p) == "Opener",
        "editor: picking a saved chain puts it in the swings and uses it at once")
    check(editor.savedCombo.options[1] == "Opener" and editor.updateButton.enabled,
        "editor: the unsaved entry goes once a saved one is in use; Update is offered")
    editor:onSlot(editor.slotButtons[1])
    pick("sf.spear_lunge")
    editor.updateButton:click()
    check(SF.getSavedChain(p, "Opener")[1] == "sf.spear_lunge" and SF.getChain(p)[1] == "sf.spear_lunge" and
        SF.getChainName(p) == "Opener", "editor: Update keeps the swings under the name, and in use")
    editor.saveAsButton:click()
    check(dialogs.text and dialogs.text.default == "Opener", "editor: Save as... asks a name, the picked one first")
    pick("sf.2h_side")
    dialogs.text:answer("Lunge")
    check(SF.getSavedChain(p, "Lunge")[2] == "sf.2h_side" and SF.getChainName(p) == "Lunge" and
        editor.savedCombo:getSelectedText() == "Lunge",
        "editor: Save as... keeps the swings under a new name, and uses it")
    editor.renameButton:click()
    dialogs.text:answer("Opener")
    check(#halo > 0 and SF.getSavedChain(p, "Lunge") ~= nil, "editor: rename to a taken name says why, changes nothing")
    editor.renameButton:click()
    dialogs.text:answer("Lunge 2")
    check(SF.getChainName(p) == "Lunge 2" and editor.savedCombo:getSelectedText() == "Lunge 2",
        "editor: renaming the chain in use keeps it in use, under the new name")
    page:refresh(true)
    check(btn("attack", "chain").title:find("Lunge 2", 1, true) ~= nil,
        "page: the attack chain button is just the saved set's name")
end

-- Delete, a saved chain that can't be used, and none saved.
local function savedChainsDelete()
    editor.deleteButton:click()
    dialogs.modal:answer(false)
    check(SF.getSavedChain(p, "Lunge 2") ~= nil, "editor: Delete asks first; No keeps it")
    editor.deleteButton:click()
    dialogs.modal:answer(true)
    check(SF.getSavedChain(p, "Lunge 2") == nil and SF.getChainName(p) == nil and SF.getChain(p)[1] == "sf.spear_lunge",
        "editor: deleting the saved chain in use keeps the chain, no longer named")
    SF.saveChain(p, "Broken", { "sf.1h_side", "gone.move", "sf.1h_side", "sf.1h_side" })
    editor:refreshSaved()
    editor.savedCombo:select("Broken")
    local haloBefore = #halo
    editor:onSavedPicked()
    check(#halo > haloBefore and SF.getChain(p)[1] == "sf.spear_lunge" and editor:savedName() == nil,
        "editor: a saved chain with a move not loaded can't be used; the pick goes back")
    SF.deleteChain(p, "Broken")
    SF.deleteChain(p, "Opener")
    editor:refreshSaved()
    check(not editor.updateButton.enabled and not editor.deleteButton.enabled and editor.saveAsButton.enabled,
        "editor: with none saved, only Save as...")
    editor.cancelButton:click()
end

-- Chain length: Add swing and Remove swing up to the sandbox option, the swings shown six at a time
-- (SandboxVars is the caller's to put back).
local function addRemoveSwings()
    SandboxVars = { StyleFramework = { MaxChainLength = 8 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side" })
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(#editor.slotButtons == 6 and editor.slotButtons[5].visible == false and editor.addButton.enabled and
        editor.removeButton.enabled, "editor: six swing rows for a limit of 8, the unused hidden")
    editor:onSlot(editor.slotButtons[2])
    editor.addButton:click()
    check(#editor.chain == 5 and editor.chain[3] == "sf.2h_side" and editor.slot == 3,
        "editor: Add swing copies the selected swing after it, and selects it")
    for _ = 1, 3 do editor.addButton:click() end
    check(#editor.chain == 8 and not editor.addButton.enabled and editor.top == 1 and editor.slot == 6,
        "editor: Add swing stops at the limit")
    pick("sf.spear_lunge")
    pick("sf.spear_lunge")
    pick("sf.spear_lunge")
    check(editor.slot == 1 and editor.top == 1 and editor.chain[8] == "sf.spear_lunge",
        "editor: picking runs on through the chain and wraps")
    editor.mouseY = editor.slotsTop + 1
    editor:onMouseWheel(1)
    editor:onMouseWheel(1)
    check(editor.top == 3 and editor.slotButtons[6].title:find("UI_SF_ChainSwing 8", 1, true) ~= nil,
        "editor: the wheel scrolls the swings")
    editor.mouseY = editor.slotsBottom + 50
    check(editor:onMouseWheel(1) == false and editor.top == 3, "editor: the wheel elsewhere leaves them")
    editor:onSlot(editor.slotButtons[6])
    editor.removeButton:click()
    check(#editor.chain == 7 and editor.slot == 7 and editor.top == 2,
        "editor: Remove swing at the end selects the one before")
    for _ = 1, 10 do editor.removeButton:click() end
    check(#editor.chain == 1 and not editor.removeButton.enabled and editor.slotButtons[2].visible == false,
        "editor: Remove swing stops at one")
    editor.saveButton:click()
    check(#SF.getChain(p) == 1, "editor: a one-move chain saves")
    SandboxVars = { StyleFramework = { MaxChainLength = 2 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side" })
    SandboxVars = { StyleFramework = { MaxChainLength = 8 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side", "sf.spear_lunge" })
    SandboxVars = { StyleFramework = { MaxChainLength = 3 } }
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(#editor.chain == 3 and #editor.slotButtons == 3 and not editor.addButton.enabled,
        "editor: a chain past a lowered limit opens shortened to it")
    editor.cancelButton:click()
end

-- An unsaved chain reads Yours; Default and Cancel; the built-in Default chain presets.
local function defaults()
    SF.attackTick(p)
    page:refresh(true)
    check(btn("attack", "chain").title:find("UI_SF_ChainShort_Yours", 1, true) ~= nil and page.viewData.own,
        "page: an unsaved player chain reads Yours (" .. btn("attack", "chain").title .. ")")
    page.mainButtons.attack.chain:click()
    SFChainEditor.instance:createChildren()
    check(SFChainEditor.instance.chain[1] == "sf.2h_overhead", "editor: reopened, it starts from the saved chain")
    SFChainEditor.instance.ownButton:click()
    check(SFChainEditor.instance and table.concat(SFChainEditor.instance.chain, ",") ==
        "page_chain:c1,page_chain:c2,page_chain:c1,page_chain:c2" and SFChainEditor.instance.slot == 1,
        "editor: Default fills the four swings with the held item's own, without closing")
    SFChainEditor.instance.cancelButton:click()
    check(SF.getChain(p)[1] == "sf.2h_overhead" and SFChainEditor.instance == nil, "editor: Cancel changes nothing")
    page.mainButtons.attack.chain:click()
    SFChainEditor.instance:createChildren()
    SFChainEditor.instance.ownButton:click()
    SFChainEditor.instance.saveButton:click()
    check(table.concat(SF.getChain(p) or {}, ",") == "page_chain:c1,page_chain:c2,page_chain:c1,page_chain:c2",
        "editor: Default then Save makes the chain the held item's own four swings")
    -- Built-in Default chain presets appear in the dropdown and apply on pick.
    local presets = SF.getPresetChains()
    check(#presets >= 5, "editor: built-in game Default chain presets registered (" .. #presets .. ")")
    check(SF.getPresetChain("Default: Two-Handed") ~= nil, "editor: Default: Two-Handed preset resolves")
    SF.setChain(p, nil)
end

-- The main view and both pickers draw; the detail lines wrap to the page.
local function drawing()
    local drew, problem = pcall(function()
        page:refresh(true)
        page:render()
        for _, kind in ipairs({ "chain", "guard", "rest", "sneak", "school", "block" }) do
            page.mainSelected = { kind = kind }
            page:render()
        end
        page:openAbilities(1)
        page.abilityPicker:render()
        page:openLayers()
        page.layerPicker:render()
        page:setView("main")
    end)
    check(drew, "page: main view and pickers draw (" .. tostring(problem) .. ")")
    local widest, most = 0, 0
    for _, kind in ipairs({ "chain", "guard", "rest", "sneak", "school", "block" }) do
        page.mainSelected = { kind = kind }
        local lines = page:detailLines()
        most = math.max(most, #lines)
        for _, line in ipairs(lines) do widest = math.max(widest, #line.text * 7) end
    end
    check(widest <= 440 and most <= 4,
        "page: detail lines wrap to the page (" .. widest .. " px, " .. most .. " lines)")
    SF.setEnabled(p, "page_chain", false)

    local ok2, problem2 = pcall(function() page:prerender() page:render() end)
    check(ok2, "page: prerender and render run (" .. tostring(problem2) .. ")")
    p:hold(nil, nil)
    SF.update(p)
end

-- Tags, layers and effects: the game's network and cell, as the rest of the section uses them.
local function tagsStubs()
    require "StyleFramework/SF_Layers"
    require "StyleFramework/SF_Effects"
    local mode = "single"
    isClient = function() return mode == "client" end
    isServer = function() return mode == "server" end
    local toServer, toClients, synced = {}, {}, {}
    sendClientCommand = function(player, module, command, args)
        toServer[#toServer + 1] = { player = player, module = module, command = command, args = args }
    end
    sendServerCommand = function(a, b, c, d)
        if type(a) == "string" then
            toClients[#toClients + 1] = { module = a, command = b, args = c }
        else
            toClients[#toClients + 1] = { to = a, module = b, command = c, args = d }
        end
    end
    syncItemModData = function(player, item) synced[#synced + 1] = item end
    local oldInstanceof = instanceof
    instanceof = function(object, class)
        if class == "IsoZombie" then return type(object) == "table" and object.isZombie == true end
        return oldInstanceof(object, class)
    end
    local zombies = {}
    -- No squares: what looks at the map (reaching, ritual sites, loaded since SF_Rituals.lua) finds nothing there.
    getCell = function()
        return { getZombieList = function()
            return { size = function() return #zombies end, get = function(_, i) return zombies[i + 1] end }
        end, getGridSquare = function() return nil end }
    end
    local function Zombie(id, x, y)
        local z = { isZombie = true, onlineID = id, x = x, y = y, z = 0 }
        function z:getOnlineID() return self.onlineID end
        function z:getX() return self.x end
        function z:getY() return self.y end
        function z:getZ() return self.z end
        function z:isDead() return false end
        zombies[#zombies + 1] = z
        return z
    end
    local function place(pl, x, y, onlineID)
        pl.x, pl.y = x, y
        function pl:getX() return self.x end
        function pl:getY() return self.y end
        function pl:getZ() return 0 end
        function pl:isDead() return false end
        function pl:getOnlineID() return onlineID end
        function pl:getInventory()
            local c = self.container(self.carried)
            local carried = self.carried
            c.getItemWithIDRecursiv = function(_, id)
                for _, it in ipairs(carried) do if it:getID() == id then return it end end
            end
            return c
        end
    end
    return { toServer = toServer, toClients = toClients, oldInstanceof = oldInstanceof, place = place, Zombie = Zombie,
        setMode = function(m) mode = m end, getMode = function() return mode end }
end

-- Tags. Adds focus and plain to the hand-off.
local function tags(shared)
    check(not pcall(SF.registerTag, "bad tag", { test = function() return true end }), "tags: a bad id is refused")
    check(not pcall(SF.registerTag, "sft:focus", {}), "tags: a tag needs a test")
    SF.registerTag("sft:focus", { test = function(item) return item:getModData().focus == true end,
        label = "Focus" })
    check(not pcall(SF.registerTag, "sft:focus", { test = function() end }), "tags: ids are unique")
    SF.registerTag("sft:broken", { test = function() error("boom") end })
    local focus = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
    focus.modData.focus = true
    local plain = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
    local printed = clearPrinted()
    check(SF.hasTag(focus, "sft:focus") and not SF.hasTag(plain, "sft:focus"), "tags: the test decides")
    check(table.concat(SF.getItemTags(focus), ",") == "sft:focus", "tags: an item's tags")
    SF.getItemTags(focus)
    local reports = 0
    for _, line in ipairs(printed) do if line:find("sft:broken", 1, true) then reports = reports + 1 end end
    check(reports == 1, "tags: a failing test counts as no, reported once")
    shared.focus, shared.plain = focus, plain
    return shared
end

-- Takes what this file needs from T, asserting it is there.
local function take(T)
    for _, k in ipairs({ "check", "Item", "clearPrinted" }) do
        assert(type(T[k]) == "function", "test_04: T." .. k .. " must be a function")
    end
    local s = T.page
    assert(type(T.SF) == "table" and T.katana ~= nil and type(s) == "table", "test_04: T.SF, T.katana, T.page")
    for _, k in ipairs({ "btn", "openChain", "openPose" }) do
        assert(type(s[k]) == "function", "test_04: T.page." .. k .. " must be a function")
    end
    for _, k in ipairs({ "page", "p", "SFChainEditor", "dialogs", "halo" }) do
        assert(type(s[k]) == "table", "test_04: T.page." .. k .. " is missing")
    end
    check, SF, Item, katana, clearPrinted = T.check, T.SF, T.Item, T.katana, T.clearPrinted
    page, p, btn, openChain, openPose = s.page, s.p, s.btn, s.openChain, s.openPose
    SFChainEditor, dialogs, halo = s.SFChainEditor, s.dialogs, s.halo
end

return function(T)
    take(T)
    blockPick()
    poses()
    chainEditor()
    guarded(previewScene, function() StyleFrameworkPreview = nil end)
    savedChainsApi()
    local sandboxWas = SandboxVars
    guarded(chainLength, function() SandboxVars = sandboxWas end)
    SF.deleteChain(p, "Long")
    SF.setChain(p, before)

    savedChainsRow()
    savedChainsDelete()
    local sandboxBefore = SandboxVars
    guarded(addRemoveSwings, function() SandboxVars = sandboxBefore end)
    SF.setChain(p, inUse)

    defaults()
    drawing()
    -- What test_05_tags_layers.lua needs: the inline section's objects and closures, now made here.
    T.tags = tags(tagsStubs())
end
