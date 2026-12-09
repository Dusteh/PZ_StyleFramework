-- Offline tests for per-item bound ability slots (SF.registerItemAbilitySlots, SF.getItemAbilitySlotCount,
-- SF.getItemAbilitySlotId, SF.getItemAbilitySlot, SF.setItemAbilitySlot, SF.useItemAbilitySlot) and server
-- syncItemModData support, plus backward compatibility with the 3 per-player slots (SF.ABILITY_SLOTS).
-- Loaded automatically by tests/offline.lua.

local function errorOf(fn, ...)
    local ok, err = pcall(fn, ...)
    return not ok and tostring(err) or nil
end

return function(T)
    local check, SF, Player, Item = T.check, T.SF, T.Player, T.Item

    local savedRunEffect = SF.runEffect
    local savedHeavy = SF.isHeavyMode
    local savedIsServer = isServer
    local savedSyncItemModData = syncItemModData

    local function restore()
        SF.runEffect = savedRunEffect
        SF.isHeavyMode = savedHeavy
        isServer = savedIsServer
        syncItemModData = savedSyncItemModData
    end

    local ok, err = pcall(function()
        local knownState = { a = true, b = true }
        local isTestPlayer = function(c) return c ~= nil and c.num == 91 end
        SF.registerAbility({
            id = "ias_bolt",
            name = "Bolt",
            known = function(c) return isTestPlayer(c) and knownState.a end,
            range = 10,
            cooldown = 0,
            aim = function(c) return c, { spell = "bolt" } end,
        })
        SF.registerAbility({
            id = "ias_wave",
            name = "Wave",
            known = function(c) return isTestPlayer(c) and knownState.b end,
            range = 10,
            cooldown = 0,
            aim = function(c) return c, { spell = "wave" } end,
        })
        SF.registerAbility({
            id = "ias_block",
            name = "Block",
            class = "block",
            known = isTestPlayer,
        })
        SF.registerAbility({
            id = "ias_sneak",
            name = "Sneak",
            class = "sneak",
            known = isTestPlayer,
            range = 4,
            aim = function(c) return c end,
        })

        -- 1. Module loading, constants & provider registration validation
        local ItemAbilities = require "StyleFramework/SF_ItemAbilities"
        check(type(ItemAbilities) == "table" and type(ItemAbilities.setup) == "function",
            "item_slots: SF_ItemAbilities module loads directly and exposes setup(SF, deps)")
        check(SF.ABILITY_SLOTS == 3, "item_slots: existing SF.ABILITY_SLOTS remains 3")
        check(SF.MAX_ITEM_ABILITY_SLOTS == 55, "item_slots: SF.MAX_ITEM_ABILITY_SLOTS is 55")
        check(type(SF.registerItemAbilitySlots) == "function", "item_slots: registerItemAbilitySlots exists")

        check(errorOf(SF.registerItemAbilitySlots, "bad id!", function() return 1 end) ~= nil,
            "item_slots: invalid provider id with spaces/symbols is rejected")
        check(errorOf(SF.registerItemAbilitySlots, 123, function() return 1 end) ~= nil,
            "item_slots: non-string provider id is rejected")
        check(errorOf(SF.registerItemAbilitySlots, string.rep("a", 49), function() return 1 end) ~= nil,
            "item_slots: provider id longer than 48 chars is rejected")
        check(errorOf(SF.registerItemAbilitySlots, "ias_bad_fn", "not_a_fn") ~= nil,
            "item_slots: non-function provider is rejected")

        local dynamicCap = 5
        SF.registerItemAbilitySlots("ias_provider_main", function(item, character)
            local ft = item and item.getFullType and item:getFullType()
            if ft == "Test.Staff" then return dynamicCap end
            if ft == "Test.Grimoire" then return 99 end
            if ft == "Test.WandFrac" then return 4.9 end
            if ft == "Test.Broken" then return -3 end
            if ft == "Test.CharScaled" then return character and character.num == 91 and 12 or 2 end
            return 0
        end)
        check(errorOf(SF.registerItemAbilitySlots, "ias_provider_main", function() return 1 end) ~= nil,
            "item_slots: duplicate provider id is rejected")

        -- Fault-isolated throwing provider + secondary higher-capacity provider
        SF.registerItemAbilitySlots("ias_provider_boom", function()
            error("boom")
        end)
        SF.registerItemAbilitySlots("ias_provider_boost", function(item)
            if item and item:getFullType() == "Test.Boosted" then return 7 end
            return nil
        end)

        local p1 = Player(91)
        local p2 = Player(92)
        local staff = Item("Test.Staff")
        local grimoire = Item("Test.Grimoire")
        local wandFrac = Item("Test.WandFrac")
        local broken = Item("Test.Broken")
        local plain = Item("Test.Plain")
        local charScaled = Item("Test.CharScaled")
        local boosted = Item("Test.Boosted")

        -- 2. Capacity resolution & clamping (1..55)
        check(SF.getItemAbilitySlotCount(nil, p1) == 0, "item_slots: nil item has 0 slots")
        check(SF.getItemAbilitySlotCount(plain, p1) == 0, "item_slots: unregistered item has 0 slots")
        check(SF.getItemAbilitySlotCount(broken, p1) == 0, "item_slots: negative capacity clamps to 0")
        check(SF.getItemAbilitySlotCount(staff, p1) == 5, "item_slots: staff reports 5 slots")
        check(SF.getItemAbilitySlotCount(grimoire, p1) == 55, "item_slots: capacity > 55 clamps to 55")
        check(SF.getItemAbilitySlotCount(wandFrac, p1) == 4, "item_slots: fractional capacity floors to integer")
        check(SF.getItemAbilitySlotCount(boosted, p1) == 7,
            "item_slots: throwing provider does not prevent later providers from matching")
        check(SF.getItemAbilitySlotCount(charScaled, p1) == 12
            and SF.getItemAbilitySlotCount(charScaled, p2) == 2,
            "item_slots: provider receives both item and character")

        -- 3. Read / write / clear / deduplicate on item modData
        check(SF.setItemAbilitySlot(p1, staff, 1, "ias_bolt") == true, "item_slots: bind slot 1 succeeds")
        check(SF.getItemAbilitySlotId(staff, 1) == "ias_bolt", "item_slots: getItemAbilitySlotId returns id")
        check(SF.getItemAbilitySlot(p1, staff, 1) == SF.getAbility("ias_bolt"),
            "item_slots: getItemAbilitySlot returns ability def")
        check(staff:getModData().SFAbilities and staff:getModData().SFAbilities.slots[1] == "ias_bolt",
            "item_slots: binding is stored in item modData.SFAbilities.slots")

        -- Full 1..55 range works on 55-slot item
        check(SF.setItemAbilitySlot(p1, grimoire, 55, "ias_wave") == true,
            "item_slots: binding slot 55 on 55-slot item succeeds")
        check(SF.getItemAbilitySlot(p1, grimoire, 55) == SF.getAbility("ias_wave"),
            "item_slots: reading slot 55 returns bound ability")
        check(SF.setItemAbilitySlot(p1, grimoire, 56, "ias_bolt") == false,
            "item_slots: slot 56 is rejected")

        -- Moving an ability to another slot on the same item deduplicates it
        check(SF.setItemAbilitySlot(p1, staff, 3, "ias_bolt") == true,
            "item_slots: moving ability to slot 3 succeeds")
        check(SF.getItemAbilitySlotId(staff, 1) == nil and SF.getItemAbilitySlotId(staff, 3) == "ias_bolt",
            "item_slots: moving clears old slot on same item")

        -- Independent across items and player slots
        check(SF.setItemAbilitySlot(p1, grimoire, 1, "ias_bolt") == true,
            "item_slots: same ability can be bound on another item")
        check(SF.getItemAbilitySlotId(staff, 3) == "ias_bolt",
            "item_slots: binding on grimoire does not clear staff")
        check(SF.setAbilitySlot(p1, 1, "ias_bolt") == true,
            "item_slots: per-player slot 1 still works")
        check(SF.setAbilitySlot(p1, 4, "ias_bolt") == false,
            "item_slots: per-player slot 4 remains rejected (SF.ABILITY_SLOTS == 3)")
        check(SF.getAbilitySlot(p1, 1) == SF.getAbility("ias_bolt")
            and SF.getItemAbilitySlot(p1, staff, 3) == SF.getAbility("ias_bolt"),
            "item_slots: per-player and per-item slots stay independent")

        -- Invalid writes are rejected without mutating modData
        check(SF.setItemAbilitySlot(p1, plain, 1, "ias_bolt") == false,
            "item_slots: item with 0 slots rejects binding")
        check(plain:getModData().SFAbilities == nil,
            "item_slots: rejected binding does not pollute plain item modData")
        check(SF.setItemAbilitySlot(p1, staff, 0, "ias_bolt") == false, "item_slots: slot 0 rejected")
        check(SF.setItemAbilitySlot(p1, staff, 6, "ias_bolt") == false, "item_slots: slot > count rejected")
        check(SF.setItemAbilitySlot(p1, staff, 1.5, "ias_bolt") == false, "item_slots: non-integer slot rejected")
        check(SF.setItemAbilitySlot(p1, staff, "1", "ias_bolt") == false, "item_slots: string slot rejected")
        check(SF.setItemAbilitySlot(nil, staff, 1, "ias_bolt") == false, "item_slots: nil character rejected")
        check(SF.setItemAbilitySlot(p1, nil, 1, "ias_bolt") == false, "item_slots: nil item rejected")
        check(SF.setItemAbilitySlot(p1, staff, 1, "ias_unknown") == false, "item_slots: unknown ability rejected")
        check(SF.setItemAbilitySlot(p1, staff, 1, 123) == false, "item_slots: non-string ability id rejected")
        check(SF.setItemAbilitySlot(p1, staff, 1, "ias_block") == false, "item_slots: block ability rejected")
        check(SF.setItemAbilitySlot(p1, staff, 1, "ias_sneak") == false, "item_slots: sneak ability rejected")

        -- Item without valid getModData table rejects both bind and clear
        local noMdItem = { getFullType = function() return "Test.Staff" end }
        local badMdItem = {
            getFullType = function() return "Test.Staff" end,
            getModData = function() return "not_a_table" end,
        }
        check(SF.setItemAbilitySlot(p1, noMdItem, 1, "ias_bolt") == false
            and SF.setItemAbilitySlot(p1, noMdItem, 1, nil) == false,
            "item_slots: item without getModData rejects bind and clear")
        check(SF.setItemAbilitySlot(p1, badMdItem, 1, "ias_bolt") == false
            and SF.setItemAbilitySlot(p1, badMdItem, 1, nil) == false,
            "item_slots: item with non-table modData rejects bind and clear")

        -- Clearing a fresh item with capacity > 0 succeeds without creating modData.SFAbilities
        local freshStaff = Item("Test.Staff")
        check(SF.setItemAbilitySlot(p1, freshStaff, 1, nil) == true
            and freshStaff:getModData().SFAbilities == nil,
            "item_slots: clearing fresh item succeeds without creating modData.SFAbilities")

        -- Clearing a slot
        check(SF.setItemAbilitySlot(p1, staff, 3, nil) == true, "item_slots: clearing slot with nil succeeds")
        check(SF.getItemAbilitySlotId(staff, 3) == nil and SF.getItemAbilitySlot(p1, staff, 3) == nil,
            "item_slots: cleared slot reads as nil")

        -- Unknown ability & capacity shrink behavior
        check(SF.setItemAbilitySlot(p1, staff, 4, "ias_bolt") == true, "item_slots: bind slot 4")
        knownState.a = false
        check(SF.getItemAbilitySlotId(staff, 4) == "ias_bolt",
            "item_slots: raw slot id stays kept while ability is unknown")
        check(SF.getItemAbilitySlot(p1, staff, 4) == nil,
            "item_slots: getItemAbilitySlot returns nil while ability is unknown")
        knownState.a = true
        check(SF.getItemAbilitySlot(p1, staff, 4) == SF.getAbility("ias_bolt"),
            "item_slots: ability returns when known again")

        dynamicCap = 2
        check(SF.getItemAbilitySlot(p1, staff, 4) == nil,
            "item_slots: slot beyond shrunken capacity returns nil")
        dynamicCap = 5
        check(SF.getItemAbilitySlot(p1, staff, 4) == SF.getAbility("ias_bolt"),
            "item_slots: slot returns when capacity grows back")

        -- 4. useItemAbilitySlot
        local sent = {}
        SF.isHeavyMode = function() return false end
        SF.runEffect = function(c, effect, target, data)
            sent[#sent + 1] = { c = c, effect = effect, target = target, data = data }
            return true
        end

        local used, why, arg
        used = SF.useItemAbilitySlot(p1, staff, 4)
        check(used == true and #sent == 1 and sent[1].effect == "sf:ability:ias_bolt",
            "item_slots: useItemAbilitySlot casts bound ability via SF.useAbility")

        used, why, arg = SF.useItemAbilitySlot(p1, staff, 1)
        check(used == false and why == "UI_SF_Ability_EmptySlot" and arg == "1",
            "item_slots: useItemAbilitySlot on empty slot reports UI_SF_Ability_EmptySlot")

        used, why, arg = SF.useItemAbilitySlot(p1, staff, 9)
        check(used == false and why == "UI_SF_Ability_EmptySlot" and arg == "9",
            "item_slots: useItemAbilitySlot on out-of-range slot reports UI_SF_Ability_EmptySlot")

        used, why, arg = SF.useItemAbilitySlot(p1, plain, 1)
        check(used == false and why == "UI_SF_Ability_EmptySlot" and arg == "1",
            "item_slots: useItemAbilitySlot on 0-slot item reports UI_SF_Ability_EmptySlot")

        knownState.a = false
        used, why = SF.useItemAbilitySlot(p1, staff, 4)
        check(used == false and why == "UI_SF_Ability_Unavailable",
            "item_slots: useItemAbilitySlot on unknown bound ability reports UI_SF_Ability_Unavailable")
        knownState.a = true

        -- 5. Server syncItemModData support
        local synced = {}
        local serverMode = true
        isServer = function() return serverMode end
        syncItemModData = function(character, item)
            synced[#synced + 1] = { character = character, item = item }
        end

        check(SF.setItemAbilitySlot(p1, staff, 2, "ias_wave") == true, "item_slots: server bind succeeds")
        check(#synced == 1 and synced[1].character == p1 and synced[1].item == staff,
            "item_slots: server bind calls syncItemModData(character, item)")

        -- Re-binding same ability in same slot is a no-op (no extra sync)
        check(SF.setItemAbilitySlot(p1, staff, 2, "ias_wave") == true and #synced == 1,
            "item_slots: idempotent re-bind does not call syncItemModData")

        -- Deduping a duplicate entry in another slot on same item triggers sync once
        staff:getModData().SFAbilities.slots[1] = "ias_wave"
        check(SF.setItemAbilitySlot(p1, staff, 2, "ias_wave") == true
            and SF.getItemAbilitySlotId(staff, 1) == nil
            and SF.getItemAbilitySlotId(staff, 2) == "ias_wave"
            and #synced == 2,
            "item_slots: deduping duplicate slot clears old slot and calls syncItemModData")

        check(SF.setItemAbilitySlot(p1, staff, 2, nil) == true, "item_slots: server clear succeeds")
        check(#synced == 3 and synced[3].character == p1 and synced[3].item == staff,
            "item_slots: server clear calls syncItemModData(character, item)")

        -- Clearing an already-empty slot is a no-op (no extra sync)
        check(SF.setItemAbilitySlot(p1, staff, 2, nil) == true and #synced == 3,
            "item_slots: clearing already-empty slot does not call syncItemModData")

        check(SF.setItemAbilitySlot(p1, staff, 99, "ias_wave") == false and #synced == 3,
            "item_slots: rejected server write does not call syncItemModData")

        serverMode = false
        check(SF.setItemAbilitySlot(p1, staff, 2, "ias_wave") == true and #synced == 3,
            "item_slots: non-server write does not call syncItemModData")
    end)

    restore()
    if not ok then
        error(err, 0)
    end
end
