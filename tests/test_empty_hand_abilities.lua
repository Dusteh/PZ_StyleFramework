-- Offline tests for empty-hand bound ability slots (SF.EMPTY_HAND_ITEM = "empty").
return function(T)
    local check, Player, SF = T.check, T.Player, T.SF

    check(SF.EMPTY_HAND_ITEM == "empty", "empty hand abilities: SF.EMPTY_HAND_ITEM is 'empty'")

    local p = Player(95)
    p.getX = function() return 10 end
    p.getY = function() return 10 end
    p.getZ = function() return 0 end
    p.isLocalPlayer = function() return true end
    p.isDead = function() return false end
    p.isRecipeKnown = function() return false end

    SF.registerAbility({
        id = "test_empty_hand_spark",
        group = "Test",
        name = "Test Empty Spark",
        known = function(c) return c == p end,
        range = 8,
        aim = function(c) return nil, { x = c:getX(), y = c:getY(), z = 0 } end,
        server = function() end,
    })
    -- Override provider for this test
    local emptyCap = 2
    SF.registerItemAbilitySlots("test_empty_hand_provider", function(item)
        if item == SF.EMPTY_HAND_ITEM then
            return emptyCap
        end
        return 0
    end)

    check(SF.getItemAbilitySlotCount(SF.EMPTY_HAND_ITEM, p) == 2,
        "empty hand abilities: provider exposes 2 slots for SF.EMPTY_HAND_ITEM")
    check(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, 1, p) == nil,
        "empty hand abilities: empty slot 1 initially nil")

    check(SF.setItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 1, "test_empty_hand_spark") == true,
        "empty hand abilities: binding known ability to empty hand slot 1 succeeds")
    check(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, 1, p) == "test_empty_hand_spark",
        "empty hand abilities: getItemAbilitySlotId reads bound id from character modData")
    local bound = SF.getItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 1)
    check(bound ~= nil and bound.id == "test_empty_hand_spark",
        "empty hand abilities: getItemAbilitySlot resolves bound ability")

    -- Deduplication across empty hand slots
    check(SF.setItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 2, "test_empty_hand_spark") == true,
        "empty hand abilities: moving ability to empty hand slot 2 succeeds")
    check(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, 1, p) == nil,
        "empty hand abilities: slot 1 cleared when deduplicated to slot 2")
    check(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, 2, p) == "test_empty_hand_spark",
        "empty hand abilities: slot 2 holds moved ability")

    -- Use bound empty hand ability
    local ok = SF.useItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 2)
    check(ok == true, "empty hand abilities: useItemAbilitySlot casts bound empty-hand ability")

    -- Clear slot
    check(SF.setItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 2, nil) == true,
        "empty hand abilities: clearing empty hand slot 2 succeeds")
    check(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, 2, p) == nil,
        "empty hand abilities: cleared empty hand slot 2 returns nil")

    -- Capacity 0 disables empty hand binding
    emptyCap = 0
    check(SF.getItemAbilitySlotCount(SF.EMPTY_HAND_ITEM, p) == 0,
        "empty hand abilities: capacity 0 disables empty hand slots")
    check(SF.setItemAbilitySlot(p, SF.EMPTY_HAND_ITEM, 1, "test_empty_hand_spark") == false,
        "empty hand abilities: binding refused when capacity is 0")

    -- Shared active ability & cycling
    SF.registerAbility({
        id = "test_empty_hand_pulse",
        group = "Test",
        name = "Test Empty Pulse",
        known = function(c) return c == p end,
        range = 8,
        aim = function(c) return nil, { x = c:getX(), y = c:getY(), z = 0 } end,
        server = function() end,
    })
    check(SF.ACTIVE_ABILITY_TARGET == "active", "active ability: SF.ACTIVE_ABILITY_TARGET is 'active'")
    check(SF.setActiveAbility(p, "test_empty_hand_spark") == true, "active ability: setActiveAbility succeeds")
    check(SF.getActiveAbilityId(p) == "test_empty_hand_spark", "active ability: getActiveAbilityId returns bound id")
    local firstCycle = SF.cycleActiveAbility(p)
    check(firstCycle ~= nil and firstCycle.id == "test_empty_hand_pulse",
        "active ability: cycleActiveAbility advances to next known ability")
    local wrapped = SF.cycleActiveAbility(p)
    check(wrapped ~= nil and wrapped.id ~= firstCycle.id,
        "active ability: cycleActiveAbility wraps around")
    check(SF.setActiveAbility(p, "test_empty_hand_pulse") == true, "active ability: select pulse for cast")
    check(SF.useActiveAbility(p) == true, "active ability: useActiveAbility casts active ability")
    check(SF.setActiveAbility(p, nil) == true and SF.getActiveAbilityId(p) == nil,
        "active ability: clearing active ability succeeds")
end
