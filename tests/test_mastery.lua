-- Masteries (SF_Mastery.lua): an overall skill's level, what it scales, what trains it, and the poses and item skills
-- it opens. Loaded by tests/offline.lua, which passes a shared table of helpers.

local function scaling(T, p)
    local check, SF = T.check, T.SF
    check(not pcall(SF.registerMastery, { id = "ms_bad" }) and not pcall(SF.registerMastery,
        { id = "ms_bad", perk = "X", scales = { power = 2 } }), "mastery: needs a skill, and scales that are functions")
    SF.registerMastery{ id = "ms_test", perk = "MsTest", xp = function() return 10 end, points = { ms_spell = 2 },
        scales = { power = function(level) return 1 + level / 10 end } }
    check(not pcall(SF.registerMastery, { id = "ms_test", perk = "MsTest" }), "mastery: an id once")
    check(SF.getMasteryPerk("ms_test") == nil and SF.getMasteryLevel(p, "ms_test") == 0
        and SF.masteryScale(p, "ms_test", "power") == 1, "mastery: without the skill in the game, level 0")
    Perks.MsTest = "MsTest"
    p.level = 7
    check(SF.getMasteryLevel(p, "ms_test") == 7 and math.abs(SF.masteryScale(p, "ms_test", "power") - 1.7) < 1e-9,
        "mastery: the level scales what it says")
    check(SF.masteryScale(p, "ms_test", "other") == 1 and SF.masteryScale(p, "no_such", "power") == 1,
        "mastery: anything else stays as it is")
end

local function training(T, p)
    local check, SF = T.check, T.SF
    local got = {}
    local wasAdd, wasClient, wasNpc = addXp, isClient, SF.isNpc
    addXp = function(who, perk, amount) got[#got + 1] = { who, perk, amount } end
    isClient = function() return false end
    SF.awardAbilityProgression(p, "ms_spell")
    check(#got == 1 and got[1][1] == p and got[1][2] == "MsTest" and got[1][3] == 20, "mastery: a use trains it")
    SF.awardAbilityProgression(p, "ms_other")
    check(#got == 1, "mastery: an ability it doesn't count doesn't")
    isClient = function() return true end
    check(SF.awardMastery(p, "ms_test", 1) == false and #got == 1, "mastery: never on a multiplayer client")
    isClient = function() return false end
    SF.isNpc = function() return true end
    check(SF.awardMastery(p, "ms_test", 1) == false and SF.getMasteryLevel(p, "ms_test") == 0,
        "mastery: never an NPC's")
    addXp, isClient, SF.isNpc = wasAdd, wasClient, wasNpc
end

local function opening(T, p)
    local check, SF = T.check, T.SF
    local rod = T.Item("MS.Rod", { weapon = true })
    p.primary = rod
    SF.registerRestPose{ id = "ms.earned", clip = "MS", known = SF.hasMastery("ms_test", 8), without = { "MS.Tome" } }
    SF.setRestPose(p, "MS.Rod", "ms.earned")
    check(SF.getRestPose(p, "MS.Rod") == nil, "mastery: a pose that opens at 8 isn't used at 7")
    p.level = 8
    check(SF.getRestPose(p, "MS.Rod").id == "ms.earned", "mastery: at 8 the same pick is")
    check(not SF.poseFits(SF.getRestPoseInfo("ms.earned"), "MS.Tome"), "poses: without leaves a hold out")
    SF.setItemSkills("MS.Rod", { "MsOwn" })
    SF.addItemSkill("MS.Rod", "MsTest")
    SF.addItemSkill("MS.Rod", "MsTest")
    SF.addItemSkill("MS.Rod", "MsMissing")
    local skills = SF.getItemSkills(rod)
    check(#skills == 2 and skills[1] == "MsOwn" and skills[2] == "MsTest", "item skills: a mod's beside the item's own")
    check(SF.getItemSkillLevel(p, rod) == 8, "item skills: the best of them counts")
    SF.setItemSkills("MS.Rod", nil)
    p.primary = nil
end

local function powerSlider(T, p)
    local check, SF = T.check, T.SF
    check(SF.masteryForAbility("ms_spell") == "ms_test" and SF.masteryForAbility("ms_other") == nil,
        "mastery power: masteryForAbility resolves registered abilities")
    p.level = 7
    local eff, raw = SF.getMasteryPowerLevel(p, "ms_test")
    check(eff == 7 and raw == 7 and SF.getRawMasteryLevel(p, "ms_test") == 7,
        "mastery power: defaults to raw perk level")

    -- Dial down to 3: effective level and scaling follow, raw level and hasMastery stay at 7.
    eff, raw = SF.setMasteryPowerLevel(p, "ms_test", 3)
    check(eff == 3 and raw == 7 and SF.getMasteryLevel(p, "ms_test") == 3
        and SF.getRawMasteryLevel(p, "ms_test") == 7,
        "mastery power: setting 3 caps effective level while raw stays 7")
    check(math.abs(SF.masteryScale(p, "ms_test", "power") - 1.3) < 1e-9,
        "mastery power: masteryScale uses dialed-down level")
    check(SF.hasMastery("ms_test", 7)(p) == true and SF.hasMastery("ms_test", 8)(p) == false,
        "mastery power: hasMastery still checks raw level")

    -- Clamping below 0 -> 0.
    eff = SF.setMasteryPowerLevel(p, "ms_test", -4)
    check(eff == 0 and SF.getMasteryLevel(p, "ms_test") == 0
        and math.abs(SF.masteryScale(p, "ms_test", "power") - 1.0) < 1e-9,
        "mastery power: negative values clamp to 0")

    -- Clamping above raw -> clamps to raw and clears cap so future level-ups track automatically.
    eff, raw = SF.setMasteryPowerLevel(p, "ms_test", 10)
    check(eff == 7 and raw == 7, "mastery power: values above raw clamp to raw")
    p.level = 9
    eff, raw = SF.getMasteryPowerLevel(p, "ms_test")
    check(eff == 9 and raw == 9 and SF.getMasteryLevel(p, "ms_test") == 9,
        "mastery power: at-max clears cap so level-ups track automatically")

    -- Ability picker slider UI test.
    SF.registerAbility{ id = "ms_spell", name = "MS Spell", group = "MS_G", known = function() return true end,
        aim = function() return true end, range = 5, perform = function() return true end }
    SF.registerAbility{ id = "ms_nomastery", name = "MS Plain", group = "MS_G", known = function() return true end,
        aim = function() return true end, range = 5, perform = function() return true end }
    local wasGetP = getSpecificPlayer
    function p:isDead() return false end
    function p:isRecipeKnown() return false end
    getSpecificPlayer = function() return p end
    local SFAbilityPicker = require "StyleFramework/SF_AbilityPicker"
    local fakePage = { player = function() return p end, setView = function() end }
    local ap = SFAbilityPicker:new(0, 0, fakePage)
    ap:initialise()
    ap:createChildren()
    p.level = 6
    SF.setMasteryPowerLevel(p, "ms_test", nil)
    ap:open(nil, "MS_G")
    local spellRow, plainRow
    for i, row in ipairs(ap.list.items) do
        if row.item.ability and row.item.ability.id == "ms_spell" then spellRow = i end
        if row.item.ability and row.item.ability.id == "ms_nomastery" then plainRow = i end
    end
    check(spellRow ~= nil and plainRow ~= nil, "mastery power UI: both test abilities listed")
    ap.list.selected = plainRow
    ap:onSelect(ap.list.items[plainRow].item)
    check(not ap.powerMinusButton.visible and not ap.powerPlusButton.visible,
        "mastery power UI: slider buttons hidden for abilities without mastery")
    ap.list.selected = spellRow
    ap:onSelect(ap.list.items[spellRow].item)
    check(ap.powerMinusButton.visible and ap.powerPlusButton.visible
        and ap.powerMinusButton.enabled and not ap.powerPlusButton.enabled,
        "mastery power UI: at max skill, minus enabled and plus disabled")
    ap:onPowerMinus()
    check(SF.getMasteryLevel(p, "ms_test") == 5 and ap.powerPlusButton.enabled,
        "mastery power UI: minus decrements effective power and enables plus")
    ap:onPowerPlus()
    check(SF.getMasteryLevel(p, "ms_test") == 6 and not ap.powerPlusButton.enabled,
        "mastery power UI: plus increments back to raw cap")
    -- Drag to 20% of 0..10 track -> level 2.
    ap:setPowerFromX(ap.powerTrackX + ap.powerTrackW * 0.2)
    check(SF.getMasteryLevel(p, "ms_test") == 2, "mastery power UI: track click at 20% sets level 2")
    -- Drag to 100% of track -> clamped to raw skill level (6).
    ap:setPowerFromX(ap.powerTrackX + ap.powerTrackW)
    check(SF.getMasteryLevel(p, "ms_test") == 6, "mastery power UI: track click past skill clamps to raw level")
    local drew, derr = pcall(function() ap:render() end)
    check(drew, "mastery power UI: picker renders with slider (" .. tostring(derr) .. ")")
    SF.setMasteryPowerLevel(p, "ms_test", nil)
    getSpecificPlayer = wasGetP
end

return function(T)
    local p = T.Player(461)
    function p:getPerkLevel(perk) return perk == "MsTest" and self.level or 1 end
    Perks = Perks or {}
    scaling(T, p)
    training(T, p)
    opening(T, p)
    powerSlider(T, p)
    Perks.MsTest = nil
end
