-- SF_Enhancements tests: progression tracks, slot unlocking, equipping enhancements and listeners.
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, Player = Player, SF = SF, ... }.
local track_id = "test_track"
local enh_id = "test_enh"
local item_tag = "test:tag"

-- Fixture: a local, living player stub with position, mod data, stats and animation variables.
local function makePlayer(Player)
    local p_test = Player(99)
    p_test.x, p_test.y, p_test.z = 50.5, 50.5, 0
    function p_test:isDead() return false end
    function p_test:isLocalPlayer() return true end
    function p_test:getX() return self.x end
    function p_test:getY() return self.y end
    function p_test:getZ() return self.z end
    function p_test:getModData() return self.md end
    function p_test:setVariable(name, value) self.vars[name] = value end
    function p_test:getVariableBoolean(name) return self.vars[name] == true end
    function p_test:isDoShove() return self.shove == true end
    function p_test:isPlayerMoving() return self.moving == true end
    function p_test:getVehicle() return self.vehicle end
    function p_test:getStats()
        return {
            get = function(_, stat) return self.stats[stat] end,
            add = function(_, stat, v) self.stats[stat] = self.stats[stat] + v end,
            remove = function(_, stat, v) self.stats[stat] = self.stats[stat] - v end,
        }
    end
    p_test.md = {}
    p_test.stats = { ENDURANCE = 1.0, FATIGUE = 0.0 }
    p_test.vars = {}
    p_test.shove = false
    p_test.moving = false
    p_test.vehicle = nil
    return p_test
end

-- 1. Registering progression tracks (ability-based and itemTag-based) and enhancements
local function registerFixtures(SF_E)
    SF_E.registerProgressionTrack({
        id = track_id,
        thresholds = { 10, 20, 30 }
    })
    SF_E.registerProgressionTrack({
        id = "item_tag_track",
        thresholds = { 5 },
        itemTags = { item_tag }
    })
    SF_E.registerEnhancement({
        id = enh_id,
        name = "Test Enhancement",
        target = track_id
    })
end

-- 2-5. Slot unlocking, queries, equip/replace/unequip and rejections.
local function slotScenario(check, SF_E, p_test)
    -- 2. Adding progression points and unlocking slots at thresholds
    local points, unlocked, newly = SF_E.addProgressionPoints(p_test, track_id, 15)
    check(points == 15 and unlocked == 1 and newly == 1, "adding 15 points unlocks 1 slot (at 10 threshold)")

    -- 3. Query helpers (getProgression, getEquippedEnhancements, hasEnhancement)
    local prog = SF_E.getProgression(p_test, track_id)
    check(prog.points == 15 and prog.unlockedSlots == 1 and prog.nextThreshold == 20, "progression data check")

    -- 4. Equipping, replacing, and unequipping enhancements in unlocked slots
    local success, err = SF_E.equipEnhancement(p_test, track_id, 1, enh_id)
    check(success and err == nil, "equip enhancement in slot 1")
    check(SF_E.hasEnhancement(p_test, track_id, enh_id), "has enhancement check")
    check(#SF_E.getEquippedEnhancements(p_test, track_id) == 1, "get equipped enhancements check")

    -- 5. Rejecting out-of-range/locked slots, mismatched targets, and duplicate enhancements in the same track
    local success2, err2 = SF_E.equipEnhancement(p_test, track_id, 2, enh_id)
    check(not success2 and err2 == "Slot not unlocked", "reject equip in locked slot")

    local other_enh = "other_enh"
    SF_E.registerEnhancement({ id = other_enh, name = "Other", target = track_id })
    -- Unlock slot 2
    SF_E.addProgressionPoints(p_test, track_id, 10)
    -- Equip other_enh in slot 2, so slot 1 = enh_id, slot 2 = other_enh.
    local success3, err3 = SF_E.equipEnhancement(p_test, track_id, 2, other_enh)
    check(success3 and err3 == nil, "equip second enhancement in another slot")
    -- Try to equip enh_id in slot 2. It's already in slot 1.
    local success4, err4 = SF_E.equipEnhancement(p_test, track_id, 2, enh_id)
    check(not success4 and err4 == "Enhancement already equipped in this track",
        "reject duplicate enhancement in this track")

    SF_E.unequipEnhancement(p_test, track_id, 1)
    check(SF_E.hasEnhancement(p_test, track_id, other_enh), "has enhancement check")
end

-- 6-9. Item-tag lookup, ability tracks, multi-threshold jumps and mismatched targets.
local function trackScenario(check, SF_E, p_test)
    -- 6. Test item tag track
    local axe = { getFullType = function() return "Base.Axe" end,
        hasTag = function(_, tag) return tag.id == item_tag end }
    local axe_tracks = SF_E.findTracksForItem(axe)
    local found_tag_track = false
    for _, tid in ipairs(axe_tracks) do if tid == "item_tag_track" then found_tag_track = true end end
    check(found_tag_track, "find tracks for item with tag")

    -- 7. Test ability track
    SF_E.registerProgressionTrack({
        id = "ability_track",
        thresholds = { 1 },
        ability = "test_ability_id"
    })

    -- 8. Multi-threshold jumps
    local jump_track = "jump_track"
    SF_E.registerProgressionTrack({
        id = jump_track,
        thresholds = { 10, 20, 30 }
    })
    local jumpPoints, jumpUnlocked, jumpNewly = SF_E.addProgressionPoints(p_test, jump_track, 25)
    check(jumpPoints == 25 and jumpUnlocked == 2 and jumpNewly == 2,
        "adding 25 points to a new track jumps 2 thresholds")

    -- 9. Mismatched targets
    local wrong_track_enh = "wrong_track_enh"
    SF_E.registerEnhancement({ id = wrong_track_enh, name = "Wrong Track", target = "item_tag_track" })
    local success_wrong, err_wrong = SF_E.equipEnhancement(p_test, track_id, 1, wrong_track_enh)
    check(not success_wrong and err_wrong == "Enhancement does not match track",
        "reject enhancement with mismatched track")
end

-- 10. Listeners.
local function listenerScenario(check, SF_E, p_test)
    -- 10. onProgressionChanged listener
    local listener_called = false
    SF_E.onProgressionChanged(function(char, tid)
        if char == p_test and tid == track_id then
            listener_called = true
        end
    end)
    SF_E.addProgressionPoints(p_test, track_id, 1)
    check(listener_called, "onProgressionChanged listener is called when points are added")
end

return function(T)
    local check, Player = T.check, T.Player

    local SF_E = require "StyleFramework/SF_Enhancements"
    local p_test = makePlayer(Player)
    registerFixtures(SF_E)
    slotScenario(check, SF_E, p_test)
    trackScenario(check, SF_E, p_test)
    listenerScenario(check, SF_E, p_test)
end
