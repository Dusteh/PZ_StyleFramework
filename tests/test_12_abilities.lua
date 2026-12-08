-- Moved from tests/offline.lua: Unified NPC Faction Apply Lists (SF_NpcFactions.lua), the Sandbox Faction Picker,
-- and the Unified Shrine System (SF_Shrines.lua) & FastTravel exempt/near-remove helpers.
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, Player = Player, SF = SF, ... }.
-- Numbered so it runs first among the modular files, right after the remaining inline sections.

-- Unified NPC Faction Apply Lists (SF_NpcFactions.lua): per-mod apply lists, faction discovery, guaranteed weapon
-- & kit rolls.
local function registerFactionLists(c)
    local check, SFApi = c.check, c.SFApi
    SFApi.registerNpcApplyList("sft_mod_a", { name = "Mod A", description = "Mod A gear and powers" })
    SFApi.registerNpcApplyList("sft_mod_b", { name = "Mod B", description = "Mod B spells" })
    check(#SFApi.getNpcApplyLists() >= 2 and SFApi.getNpcApplyList("sft_mod_a").name == "Mod A",
        "npc factions: each mod registers its own apply list")

    SFApi.addNpcWeapon("sft_faction_blade", {
        type = "TestMod.FactionBlade",
        applyList = "sft_mod_a",
        chance = 0, -- 0% random chance: ONLY granted via apply list!
    })
    SFApi.registerNpcAbilityKit("sft_faction_kit", {
        applyList = "sft_mod_b",
        chance = 0, -- 0% random chance: ONLY granted via apply list!
        minAbilities = 1,
        maxAbilities = 1,
        abilities = { "sft_npc_bolt" },
    })

    -- Register a mock NPC kind with faction() and factions() hooks.
    SFApi.registerNpcKind("sft_fac_npc", {
        is = function(npc) return type(npc) == "table" and npc.isFacNpc == true end,
        present = function() return true end,
        id = function(npc) return npc.uid end,
        faction = function(npc) return npc.facId, npc.facName end,
        factions = function()
            return { { id = "order_1", name = "The First Order" }, { id = "raiders", name = "Raiders" } }
        end,
    })
end

local function applyListRolls(c)
    local check, SFApi = c.check, c.SFApi
    local discovered = SFApi.discoverNpcFactions()
    local foundOrder = false
    for _, f in ipairs(discovered) do
        if f.key == "sft_fac_npc:order_1" and f.name == "The First Order" then foundOrder = true end
    end
    check(foundOrder, "npc factions: discovers factions from loaded NPC kinds")

    local npcOrder = { isFacNpc = true, uid = "fac_npc_1", facId = "order_1", facName = "The First Order" }
    local fKey = SFApi.npcFaction(npcOrder)
    check(fKey == "sft_fac_npc:order_1", "npc factions: resolves kind:factionId from NPC")

    -- Before adding to apply list: 0% random chance -> neither weapon nor kit granted.
    local beforeW = SFApi._Npcs.weaponFor(npcOrder.uid, "Base.Crowbar", fKey)
    check(beforeW == nil or beforeW.id ~= "sft_faction_blade",
        "npc factions: unlisted faction does not receive 0%-chance applyList weapon")
    check(not SFApi.isNpcInApplyList("sft_mod_b", npcOrder),
        "npc factions: unlisted faction is not in apply list")

    -- Add faction to Mod A's apply list -> guaranteed weapon; Mod B stays independent!
    SFApi.setNpcApplyListFaction("sft_mod_a", fKey, true)
    local w = SFApi._Npcs.weaponFor(npcOrder.uid, "Base.Crowbar", fKey)
    check(w ~= nil and w.id == "sft_faction_blade",
        "npc factions: faction on Mod A's apply list is guaranteed Mod A's weapon")
    check(not SFApi.isNpcInApplyList("sft_mod_b", npcOrder),
        "npc factions: Mod A's list does not affect Mod B's list")

    -- Add faction to Mod B's apply list -> guaranteed kit abilities!
    SFApi.setNpcApplyListFaction("sft_mod_b", fKey, true)
    local abils = SFApi.getNpcAbilities(npcOrder)
    local hasBolt = false
    for _, a in ipairs(abils) do if a == "sft_npc_bolt" then hasBolt = true end end
    check(hasBolt, "npc factions: faction on Mod B's apply list is guaranteed Mod B's kit ability")

    SFApi.clearNpcApplyList("sft_mod_a")
    SFApi.clearNpcApplyList("sft_mod_b")
    check(SFApi.countNpcApplyListFactions("sft_mod_a") == 0, "npc factions: clearNpcApplyList empties list")
end

local function sandboxStringList(c)
    local check, SFApi = c.check, c.SFApi
    -- Sandbox string option: merges comma/semicolon-separated kind:factionId or bare factionId entries
    -- (case-insensitive).
    local sbVal = "SFT_FAC_NPC:ORDER_1, raiders ; "
    SFApi.registerNpcApplyList("sft_mod_sb", {
        name = "Mod SB",
        sandbox = function() return sbVal end,
    })
    check(SFApi.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:order_1"),
        "npc factions: sandbox string matches kind:factionId case-insensitively")
    check(SFApi.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:raiders"),
        "npc factions: sandbox string matches bare factionId across any kind")
    check(not SFApi.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:other"),
        "npc factions: sandbox string does not match unlisted faction")
    check(SFApi.countNpcApplyListFactions("sft_mod_sb") == 2,
        "npc factions: countNpcApplyListFactions includes sandbox entries")
    sbVal = ""
    check(SFApi.countNpcApplyListFactions("sft_mod_sb") == 0,
        "npc factions: clearing sandbox string removes sandbox entries")
end

local function discoverModFactions(c)
    local check, SFApi = c.check, c.SFApi
    -- Echoes string contactFactions & Project A-Life Catalog.current discovery.
    c.prevEoH, c.prevALife = rawget(_G, "EchoesOfHumanity"), rawget(_G, "ProjectALife")
    EchoesOfHumanity = {
        FieldOperations = {
            contactFactions = {
                ["[KS]"] = "Command",
                ["[RDR]"] = "Raiders",
            },
        },
    }
    ProjectALife = {
        Catalog = {
            current = {
                factionOrder = {
                    { id = "alife_kettle", about = { title = "Kettle Works Crew" } },
                    { id = "alife_ems", general = { name = "County EMS" } },
                },
                factions = {
                    alife_kettle = { id = "alife_kettle", about = { title = "Kettle Works Crew" } },
                    alife_ems = { id = "alife_ems", general = { name = "County EMS" } },
                },
            },
        },
    }
    local d2 = SFApi.discoverNpcFactions()
    local foundKs, foundKettle = false, false
    for _, f in ipairs(d2) do
        if f.key == "echoes:[KS]" and f.name == "Command [KS]" then foundKs = true end
        if f.key == "alife:alife_kettle" and f.name == "Kettle Works Crew" then foundKettle = true end
    end
    check(foundKs, "npc factions: discovers Echoes string contactFactions with friendly name")
    check(foundKettle, "npc factions: discovers Project A-Life Catalog.current factions with title")
    c.d2 = d2
end

local function sandboxOptionList(c)
    local check, SFApi, d2 = c.check, c.SFApi, c.d2
    -- sandboxOption auto-registers sandbox option and synthesizes SandboxVars reader.
    c.prevSV = rawget(_G, "SandboxVars")
    SandboxVars = { TestModSB = { NpcApplyFactions = "echoes:[KS], alife:alife_kettle" } }
    SFApi.registerNpcApplyList("sft_mod_auto_sb", {
        name = "Auto SB",
        sandboxOption = "TestModSB.NpcApplyFactions",
    })
    check(SFApi.isSandboxFactionOption("TestModSB.NpcApplyFactions"),
        "npc factions: registerNpcApplyList with sandboxOption registers sandbox faction option")
    check(not SFApi.isSandboxFactionOption("TestModSB.OtherOption"),
        "npc factions: unregistered sandbox option is not a sandbox faction option")
    check(SFApi.isFactionInApplyList("sft_mod_auto_sb", "echoes:[KS]"),
        "npc factions: sandboxOption synthesizes SandboxVars reader automatically")
    check(SFApi.resolveNpcFactionLabel("echoes:[KS]", d2) == "[Echoes of Humanity] Command [KS]",
        "npc factions: resolveNpcFactionLabel resolves known faction friendly label")
    check(SFApi.formatNpcFactionList(SFApi.parseNpcFactionList(" echoes:[KS] ; ECHOES:[ks], alife:alife_kettle "))
        == "echoes:[KS], alife:alife_kettle",
        "npc factions: parse/format deduplicates and normalizes faction list")
end

local function stubPanelGeometry()
    if not ISPanel.createChildren then function ISPanel:createChildren() end end
    if not ISPanel.setWidth then function ISPanel:setWidth(width) self.width = width end end
    if not ISPanel.getWidth then function ISPanel:getWidth() return self.width end end
    if not ISPanel.getHeight then function ISPanel:getHeight() return self.height end end
    if not ISPanel.getRight then function ISPanel:getRight() return (self.x or 0) + (self.width or 0) end end
    if not ISPanel.getX then function ISPanel:getX() return self.x or 0 end end
    if not ISPanel.getY then function ISPanel:getY() return self.y or 0 end end
    if not ISPanel.setX then function ISPanel:setX(v) self.x = v end end
    if not ISPanel.setY then function ISPanel:setY(v) self.y = v end end
end

local function stubPanelChildren()
    if not ISPanel.addChild then
        function ISPanel:addChild(child)
            self.children = self.children or {}
            self.children[#self.children + 1] = child
            child.parent = self
        end
    end
    if not ISPanel.removeChild then
        function ISPanel:removeChild(child)
            if not self.children then return end
            for i = #self.children, 1, -1 do
                if self.children[i] == child then table.remove(self.children, i) end
            end
        end
    end
end

local function stubPickerUi(c)
    -- Sandbox Faction Picker widget & screen hooks smoke test.
    package.preload["ISUI/ISPanel"] = function() end
    package.preload["ISUI/ISButton"] = function() end
    package.preload["ISUI/ISTextBox"] = function() end
    c.prevISPanel = rawget(_G, "ISPanel")
    c.prevRowAt = ISScrollingListBox.rowAt
    ISPanel = ISPanelJoypad
    stubPanelGeometry()
    stubPanelChildren()
    function ISScrollingListBox:derive(_)
        local cls = {}
        setmetatable(cls, { __index = ISScrollingListBox })
        cls.__index = cls
        return cls
    end
    local origListNew = ISScrollingListBox.new
    c.origListNew = origListNew
    ISScrollingListBox.new = function(cls, x, y, listW, h)
        local l = origListNew(cls, x, y, listW, h)
        l.itemheight = 22
        l.rowAt = function(self, _, py)
            return math.floor(py / self.itemheight) + 1
        end
        return setmetatable(l, { __index = function(t, k) return rawget(cls, k) or ISScrollingListBox[k] end })
    end

    c.prevSandboxScreen = rawget(_G, "SandboxOptionsScreen")
    c.origCreated = 0
    SandboxOptionsScreen = {
        createControlForSetting = function(_, setting)
            c.origCreated = c.origCreated + 1
            return { Type = "ISTextEntryBox", setting = setting }
        end,
    }
end

local function pickerHooks(c)
    local check, SFApi = c.check, c.SFApi
    require "StyleFramework/SF_SandboxFactionPicker"
    SFApi._SandboxFactionPicker.install()

    local ctrl = SandboxOptionsScreen:createControlForSetting({ name = "TestModSB.NpcApplyFactions", text = "" }, "tip")
    check(ctrl and ctrl.sfFactionPicker == true,
        "sandbox faction picker: SandboxOptionsScreen hook builds picker for registered option")
    local plain = SandboxOptionsScreen:createControlForSetting({ name = "TestModSB.OtherOption", text = "" }, "tip")
    check(plain and plain.Type == "ISTextEntryBox" and c.origCreated == 1,
        "sandbox faction picker: SandboxOptionsScreen hook leaves unrelated options untouched")
    return ctrl
end

local function pickerInteractions(c, ctrl)
    local check = c.check
    ctrl:createChildren()
    check(#ctrl.combo.options >= 3,
        "sandbox faction picker: pre-populates dropdown with known factions")
    check(ctrl:getText() == "", "sandbox faction picker: starts empty when setting text is empty")

    -- Select first known faction from dropdown -> added to selected list & removed from dropdown.
    local beforeOpts = #ctrl.combo.options
    local firstKey = ctrl.availableKeys[1]
    ctrl.combo.selected = 2
    ctrl:onComboSelect(ctrl.combo)
    check(ctrl:getText() == firstKey,
        "sandbox faction picker: picking from dropdown adds faction to selected list")
    check(#ctrl.selectedList.items == 1 and #ctrl.combo.options == beforeOpts - 1,
        "sandbox faction picker: selected faction moves from dropdown to selected list")

    -- Click Remove button on row 1 -> removed from selected list & restored to dropdown.
    local btnX = ctrl.selectedList:removeButtonRect(0, ctrl.selectedList.itemheight)
    ctrl.selectedList:onMouseDown(btnX + 5, 5)
    check(ctrl:getText() == "" and #ctrl.selectedList.items == 0 and #ctrl.combo.options == beforeOpts,
        "sandbox faction picker: clicking Remove button removes faction and restores it to dropdown")

    -- setText restores saved sandbox values with friendly labels.
    ctrl:setText("echoes:[KS], alife:alife_kettle")
    check(#ctrl.selectedList.items == 2 and ctrl.selectedList.items[1].text == "[Echoes of Humanity] Command [KS]",
        "sandbox faction picker: setText populates selected list with friendly labels")
end

local function restoreFactionGlobals(c)
    -- Restore globals & stubs.
    ISScrollingListBox.new = c.origListNew
    ISScrollingListBox.rowAt = c.prevRowAt
    ISPanel = c.prevISPanel
    SandboxOptionsScreen = c.prevSandboxScreen
    SandboxVars = c.prevSV
    EchoesOfHumanity = c.prevEoH
    ProjectALife = c.prevALife
    c.NF.reset()
end

local function npcFactions(check)
    local SFApi = require "StyleFramework/SF_NpcAbilities"
    local c = { check = check, SFApi = SFApi, NF = SFApi._NpcFactions }
    c.NF.reset()
    registerFactionLists(c)
    applyListRolls(c)
    sandboxStringList(c)
    discoverModFactions(c)
    sandboxOptionList(c)
    stubPickerUi(c)
    pickerInteractions(c, pickerHooks(c))
    restoreFactionGlobals(c)
end

-- Unified Shrine System (SF_Shrines.lua) & FastTravel exempt/near-remove helpers.
local function shrineFastTravel(check, SFApi)
    -- FastTravel exemptFromLimit + removeTravelAnchorsNear
    SFApi.registerFastTravel("sft_shrine_ft", { maxAnchors = 1 })
    local md = {}
    local p = {
        getModData = function() return md end,
        getX = function() return 100 end,
        getY = function() return 200 end,
        getZ = function() return 0 end,
        isDead = function() return false end,
    }
    local a1 = SFApi.saveTravelAnchor(p, "sft_shrine_ft", "Home", { x = 10, y = 20, z = 0 })
    check(a1 ~= nil, "shrine ft: saves normal anchor up to maxAnchors=1")
    local a2, why2 = SFApi.saveTravelAnchor(p, "sft_shrine_ft", "Second", { x = 30, y = 40, z = 0 })
    check(a2 == nil and why2 == "limit_reached", "shrine ft: normal anchor respects maxAnchors")
    local a3 = SFApi.saveTravelAnchor(p, "sft_shrine_ft", "Occult Altar", { x = 50, y = 60, z = -1 },
        { exemptFromLimit = true, tag = "shrine" })
    check(a3 ~= nil and a3.exemptFromLimit == true, "shrine ft: exemptFromLimit bypasses maxAnchors")
    local removed = SFApi.removeTravelAnchorsNear(p, "sft_shrine_ft", 51, 60, -1, 3, "shrine")
    check(removed == 1 and #SFApi.getTravelAnchors(p, "sft_shrine_ft") == 1,
        "shrine ft: removeTravelAnchorsNear removes bound shrine anchor on pickup")
    return p
end

local function shrineActions(check, SFApi, SH, p)
    -- Shrine registration, action execution, pickup hook, and NPC summon roll
    local pickedUp = false
    SFApi.registerShrine("sft_altar", {
        name = "Test Altar",
        spritePrefix = "sft_altar_01_",
        actions = {
            {
                id = "bless",
                name = "Bless",
                kind = "instant",
                execute = function() return true, "Blessed" end,
            },
        },
        onPickup = function() pickedUp = true end,
    })
    check(SFApi.getShrineForSprite("sft_altar_01_3") ~= nil and SFApi.getShrineForSprite("other_0") == nil,
        "shrines: spritePrefix matches shrine sprites")
    local okAct, msgAct = SFApi.executeShrineAction(p, "sft_altar", "bless", nil, nil)
    check(okAct and msgAct == "Blessed", "shrines: executeShrineAction invokes action handler")
    SH.notifyPickup(p, 50, 60, -1, "sft_altar_01_0")
    check(pickedUp, "shrines: notifyPickup triggers onPickup hook")
end

local function shrineSummon(check, SFApi, p)
    -- NPC summon roll (succeeds when roll < chance, fails when roll >= chance)
    local npcX, npcY = 0, 0
    local mockNpc = {
        isDead = function() return false end,
        teleportTo = function(_, x, y) npcX, npcY = x, y end,
    }
    local target = { id = "npc:1", kind = "npc", name = "Jane Doe", ref = mockNpc }
    local okFail = SFApi.summonCharacter(p, target, { npcSuccessChance = 60, rollFn = function() return 75 end })
    check(not okFail and npcX == 0, "shrines: NPC summon fails when roll >= chance")
    local okSum = SFApi.summonCharacter(p, target, { npcSuccessChance = 60, rollFn = function() return 30 end })
    check(okSum and npcX == 101.5 and npcY == 200.5, "shrines: NPC summon teleports NPC when roll < chance")
end

local function consumeOnRead(check, SFApi, SH)
    -- Consume-on-read (single-use Holos / Tomes destroyed after reading)
    local removedItem, saidMsg = nil, nil
    SFApi.registerConsumeOnRead("TestMod.Holo", "Burned out")
    local mockCont = { Remove = function(_, it) removedItem = it end }
    local mockHolo = { getFullType = function() return "TestMod.HoloPush" end,
        getContainer = function() return mockCont end }
    local mockBook = { getFullType = function() return "Base.Book" end, getContainer = function() return mockCont end }
    local mockReader = { Say = function(_, m) saidMsg = m end }
    check(not SH.checkConsumeOnRead(mockReader, mockBook) and removedItem == nil,
        "shrines: consume-on-read ignores non-matching books")
    check(SH.checkConsumeOnRead(mockReader, mockHolo) and removedItem == mockHolo and saidMsg == "Burned out",
        "shrines: consume-on-read destroys matching holo/tome after reading")
end

local function shrines(check)
    local SFApi = require "StyleFramework/SF_Shrines"
    local SH = SFApi._Shrines
    SH.reset()
    local p = shrineFastTravel(check, SFApi)
    shrineActions(check, SFApi, SH, p)
    shrineSummon(check, SFApi, p)
    consumeOnRead(check, SFApi, SH)
    SH.reset()
end

return function(T)
    npcFactions(T.check)
    shrines(T.check)
end
