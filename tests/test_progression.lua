-- Progression at work (SF_Progression.lua) in single player, and the Styles page's progress view
-- (SF_ProgressionView.lua). Multiplayer: test_relay_enhancements.lua.
local TRACK = "tpr_fire"

local function caster(T, num)
    local p = T.Player(num)
    function p:getX() return 10 end
    function p:getY() return 10 end
    function p:getZ() return 0 end
    function p:getOnlineID() return num end
    function p:isRecipeKnown() return false end
    p.knows = { tpr_spark = true, tpr_ward = true, tpr_heal = true }
    return p
end

local function register(SF, seen)
    local function ability(id, def)
        def.id, def.name, def.range = id, "UI_" .. id, 3
        def.known = function(c) return c.knows ~= nil and c.knows[id] == true end
        def.aim = function(c) return c end
        SF.registerAbility(def)
    end
    ability("tpr_spark", { cost = { endurance = 0.2 }, cooldown = 4, server = function(c)
        seen.pierce = SF.getAbilityStat(c, "tpr_spark", "pierce")
        return seen.result
    end })
    ability("tpr_inferno", {})
    ability("tpr_ward", { class = "sneak" })
    ability("tpr_heal", {})
    SF.registerProgressionTrack{ id = "tpr_life", name = "UI_TPR_Life", thresholds = { 2 },
        abilities = { tpr_heal = 1 } }
    SF.registerEnhancement{ id = "tpr_balm", name = "UI_TPR_Balm", target = "tpr_life", stats = { cost = -5 } }
    SF.registerProgressionTrack{ id = TRACK, name = "UI_TPR_Fire", description = "UI_TPR_Fire_Desc",
        thresholds = { 2, 6 }, abilities = { tpr_spark = 1, tpr_inferno = 3, tpr_ward = 2 } }
    SF.registerEnhancement{ id = "tpr_pierce", name = "UI_TPR_Pierce", description = "UI_TPR_Pierce_Desc",
        target = TRACK, abilities = { "tpr_spark" }, stats = { pierce = 1 } }
    SF.registerEnhancement{ id = "tpr_thrift", name = "UI_TPR_Thrift", target = TRACK,
        stats = { cost = -25, cooldown = function() return -50 end, pierce = 2 } }
end

local function growing(T, seen, p)
    local check, SF = T.check, T.SF
    local function points() return SF.getProgression(p, TRACK).points end
    local function use(id)
        T.advanceClock(60000)
        return SF.useAbility(p, id or "tpr_spark")
    end
    use()
    check(points() == 1, "progression: a use gives the ability's points")
    seen.result = false
    use()
    check(points() == 1, "progression: a use its effect cancels gives none")
    seen.result = nil
    T.advanceClock(60000)
    SF.useSneakAbility(p, "tpr_ward")
    check(points() == 3, "progression: a sneak ability counts too")
    check(not SF.knowsAbility(p, "tpr_inferno"), "progression: points teach no ability")
    p.knows.tpr_inferno = true
    local slotted = SF.setAbilitySlot(p, 1, "tpr_inferno")
    check(slotted and use("tpr_inferno") == true and points() == 6, "progression: ... to slot and to use")
    SandboxVars = SandboxVars or {}
    local was = SandboxVars.StyleFramework
    SandboxVars.StyleFramework = { ProgressionRate = 0 }
    use()
    check(points() == 6, "progression: a rate of 0 stops it")
    SandboxVars.StyleFramework = { ProgressionRate = 2 }
    use()
    check(points() == 8, "progression: a rate of 2 doubles it")
    SandboxVars.StyleFramework = was
end

local function enhancing(T, seen, p)
    local check, SF = T.check, T.SF
    local spark = SF.getAbility("tpr_spark")
    check(SF.abilityCost(p, spark).endurance == 0.2 and SF.abilityCooldown(p, spark) == 4,
        "progression: cost and cooldown are the ability's own with nothing equipped")
    check(SF.getFreeEnhancementSlot(p, TRACK) == 1, "progression: the first slot is free")
    SF.equipEnhancement(p, TRACK, 1, "tpr_pierce")
    SF.equipEnhancement(p, TRACK, 2, "tpr_thrift")
    check(SF.getFreeEnhancementSlot(p, TRACK) == nil and SF.getEnhancementSlot(p, TRACK, "tpr_thrift") == 2,
        "progression: both slots are taken")
    check(math.abs(SF.abilityCost(p, spark).endurance - 0.15) < 1e-9 and SF.abilityCooldown(p, spark) == 2,
        "progression: an enhancement's cost and cooldown are applied")
    T.advanceClock(60000)
    SF.useAbility(p, "tpr_spark")
    check(seen.pierce == 3, "progression: the ability's effect reads what's equipped, added up")
    check(SF.getAbilityStat(p, "tpr_inferno", "pierce") == 2,
        "progression: an enhancement of one ability stays its own")
    check(SF.getTrackStat(p, TRACK, "pierce") == 3 and SF.getAbilityStat(p, "nobody", "pierce") == 0,
        "progression: a track's stat, and none for an ability without a track")
    SF.registerEnhancement{ id = "tpr_free", name = "Free", target = TRACK, stats = { cost = -500 } }
    SF.unequipEnhancement(p, TRACK, 2)
    SF.equipEnhancement(p, TRACK, 2, "tpr_free")
    check(math.abs(SF.abilityCost(p, spark).endurance - 0.02) < 1e-9, "progression: a cost never falls below a tenth")
    SF.unequipEnhancement(p, TRACK, 1)
    SF.unequipEnhancement(p, TRACK, 2)
end

local function rowTexts(view)
    local out = {}
    for i, item in ipairs(view.list.items) do out[i] = item.item.kind .. ":" .. item.text end
    return table.concat(out, "|")
end

local function viewing(T, p)
    local check, SF = T.check, T.SF
    local View = require "StyleFramework/SF_ProgressionView"
    local was = { getSpecificPlayer, getText, getTextOrNull, HaloTextHelper }
    getSpecificPlayer = function() return p end
    getText = function(key, ...) return table.concat({ key, ... }, " ") end
    getTextOrNull = function() return nil end
    local halo = {}
    HaloTextHelper = { addGoodText = function(_, text) halo[#halo + 1] = text end }
    local ok, err = pcall(function()
        SF.setActiveAbility(p, "tpr_inferno")
        local page = require("StyleFramework/SF_StylePage"):new(0, 8, p.num)
        page:initialise()
        page:createChildren()
        check(page.mainButtons.progression.ability.visible == true,
            "progress view: its button shows once there's a track")
        page.mainButtons.progression.ability:click()
        local view = page.progressionView
        check(page.view == "progression" and view.visible == true and page.abilityPicker.visible == false,
            "progress view: the button opens it")
        p.modData.StyleFramework.progression[TRACK].points = 2
        page:refresh(false)
        check(rowTexts(view):find("track:UI_TPR_Fire|heading:UI_SF_Progress_Enhancements|"
            .. "enhancement:Free|enhancement:UI_TPR_Pierce|enhancement:UI_TPR_Thrift", 1, true) == 1,
            "progress view: the track and its enhancements (" .. rowTexts(view) .. ")")
        local y = 0
        for _, item in ipairs(view.list.items) do y = View.drawRow(view.list, y, item) end
        check(y == 24 * #view.list.items, "progress view: every row draws")
        check(view.equipButton.enabled == true and view.equipButton.title == "UI_SF_Progress_Fold",
            "progress view: a track's row folds with the button")
        local function pick(text)
            for i, item in ipairs(view.list.items) do
                if item.text == text then
                    view.list.selected = i
                    view:onSelect(item.item)
                end
            end
        end
        local function note(text)
            for _, item in ipairs(view.list.items) do
                if item.text == text then return item.item.note end
            end
        end
        local function has(text) return rowTexts(view):find(text, 1, true) ~= nil end
        local function click(text)
            for _, item in ipairs(view.list.items) do
                if item.text == text then return view:onClick(item.item) end
            end
        end
        check(has("track:UI_TPR_Life") and not has("UI_TPR_Balm"), "progress view: other tracks start folded")
        click("UI_TPR_Life")
        check(has("enhancement:UI_TPR_Balm") and view:selectedRow().text == "UI_TPR_Life",
            "progress view: a click opens one and picks it")
        click("UI_TPR_Life")
        check(not has("UI_TPR_Balm"), "progress view: and another folds it")
        pick("UI_TPR_Fire")
        view.equipButton:click()
        check(not has("UI_TPR_Pierce") and view.equipButton.title == "UI_SF_Progress_Unfold",
            "progress view: the active ability's folds too")
        view:refresh(false)
        check(not has("UI_TPR_Pierce"), "progress view: and stays folded")
        SF.setActiveAbility(p, "tpr_heal")
        view:refresh(false)
        check(rowTexts(view):find("track:UI_TPR_Life|heading:UI_SF_Progress_Enhancements|enhancement:UI_TPR_Balm|", 1,
            true) == 1 and not has("UI_TPR_Pierce"), "progress view: another active ability's comes first, open ("
            .. rowTexts(view) .. ")")
        y = 0
        for _, item in ipairs(view.list.items) do y = View.drawRow(view.list, y, item) end
        SF.setActiveAbility(p, "tpr_inferno")
        view:refresh(false)
        check(rowTexts(view):find("track:UI_TPR_Fire|heading", 1, true) == 1 and not has("UI_TPR_Balm"),
            "progress view: back to the first, it opens again")
        check(note("UI_TPR_Pierce") == "", "progress view: with a slot free, an enhancement is ready to equip")
        pick("UI_SF_Progress_Enhancements")
        check(view.equipButton.enabled == false and #view:detailLines() == 0, "progress view: the heading is only that")
        view:refresh(true)
        check(view:selectedRow().kind == "track", "progress view: and doesn't stay picked")
        pick("UI_TPR_Pierce")
        check(view:detailLines()[1].text == "UI_TPR_Pierce_Desc", "progress view: an enhancement's description")
        view.equipButton:click()
        check(SF.hasEnhancement(p, TRACK, "tpr_pierce") and view.equipButton.title == "UI_SF_Progress_Unequip",
            "progress view: equips it, and offers to take it out")
        pick("UI_TPR_Thrift")
        check(view.equipButton.enabled == false and note("UI_TPR_Thrift") == "UI_SF_Progress_SlotAt 6"
            and note("UI_TPR_Pierce") == "", "progress view: with no slot free, the rest say when one opens")
        y = 0
        for _, item in ipairs(view.list.items) do y = View.drawRow(view.list, y, item) end
        p.modData.StyleFramework.progression[TRACK].points = 0
        view:refresh(true)
        check(note("UI_TPR_Thrift") == "UI_SF_Progress_SlotAt 2", "progress view: the first slot's points before any")
        p.modData.StyleFramework.progression[TRACK].points = 6
        SF.equipEnhancement(p, TRACK, 2, "tpr_free")
        view:refresh(true)
        check(note("UI_TPR_Thrift") == "UI_SF_Progress_SlotsFull", "progress view: every slot open and taken")
        SF.unequipEnhancement(p, TRACK, 2)
        p.modData.StyleFramework.progression[TRACK].points = 2
        view:refresh(true)
        pick("UI_TPR_Pierce")
        view.equipButton:click()
        check(not SF.hasEnhancement(p, TRACK, "tpr_pierce"), "progress view: takes it out")
        view:onBack()
        check(page.view == "main" and view.visible == false, "progress view: goes back to the sections")

        SF.addProgressionPoints(p, TRACK, 4)
        check(#halo >= 1 and halo[1] == "UI_SF_Progress_SlotOpened UI_TPR_Fire", "progress view: says a slot opened")
        local said = #halo
        SF.setProgressionPoints(p, TRACK, 60, true)
        check(#halo == said, "progress view: says nothing of a joining player's saved points")
    end)
    getSpecificPlayer, getText, getTextOrNull, HaloTextHelper = was[1], was[2], was[3], was[4]
    check(ok, "progress view: runs without error: " .. tostring(err))
end

return function(T)
    local seen, p = {}, caster(T, 81)
    require "StyleFramework/SF_Abilities"
    register(T.SF, seen)
    growing(T, seen, p)
    enhancing(T, seen, p)
    viewing(T, p)
    T.SF.setAbilitySlot(p, 1, nil)
end
