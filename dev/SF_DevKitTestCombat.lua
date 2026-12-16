-- In-game tests of Style Framework's guard and enhancements (dev only); they extend SFTest
-- (dev/SF_DevKitTest.lua, loaded first) and add their results to its log (SFTest._writeTestLog).
--
--   SFTest.guard()   Block abilities (SF_Block.lua), at once, standing in the open: the framework's block stays out of
--                    the slots and SF.useAbility; picking it for the guard; with a katana in hand and the guard up, a
--                    docile zombie's crowbar blow from in front is blocked (chances at 100%) for endurance, and one
--                    from behind isn't. Your hand, pick, endurance and the sandbox are put back. Same log.
--   SFTest.poses()   Poses by hold (SF_Poses.lua): with a crowbar and a torch in hand, every kind is stock by default,
--                    the pair's pick isn't the crowbar's, stock can be picked, and the rest pose shows while you
--                    stand. Then you have 15 seconds to walk a few steps: the two-handed walk must show. Your hands
--                    and picks are put back. Same log, "poses: N checks, 0 failed".
--   SFTest.enhancements()  Progression and enhancements (SF_Enhancements.lua), at once, on the dev kit's sfdev_track
--                    and sfdev_enh: registered (a track for the katana), slot 1 locked with no points, 2 points
--                    unlock it, sfdev_enh equips there, slot 2 stays locked, SFDevKit.enhancements() lists it, it
--                    unequips; then Dev: Spark's points, and its halved
--                    cooldown with sfdev_enh. Your state on sfdev_track is put back. Results added to the same
--                    log, ending with "enhancements: N checks, 0 failed".
--   SFTest.progressWindow()  The Styles tab's progress view, at once, with an ability active that has a track: its
--                    track is first and open, the next is folded, and a click folds and opens each. The window is left
--                    open
--                    to look at. Same log.
--   SFTest.cooldownBar()  The overhead cooldown bar, 6 seconds, with an ability in a slot: a pretend cooldown and two
--                    lines of text over your head, for you to see they don't touch. Zoom in and out meanwhile. Same
--                    log.
--   SFTest.abilityPicker()  The Styles tab's ability picker, at once, with two abilities known: one button row (Save,
--                    Clear, Use, Cancel); opened on slot 1 with
--                    the last one in it, that one is picked and its group is first and open; Save keeps it; Clear
--                    empties
--                    the slot. Your slots are put back, and the picker is left open on slot 1. Same log.
--   SFTest.swings()  Swing handlers (SF.registerSwing), 15 seconds: a shove made as Push Vehicle makes one must be
--                    heard as a shove; then aim and attack once, which must be heard as an attack. Same log.
--   SFTest.credit()  Credit for powers (SF_Credit.lua), at once: with a crowbar in hand, SF.damageCharacter on a
--                    zombie a tile in front counts one strike towards the crowbar as favourite weapon and no kill;
--                    a killing one counts in Zombies Killed too. Your hands, kills and favourite counts are put back.
--                    Same log, "credit: N checks, 0 failed".
--   SFTest.hotbarPair()  Paired hotbar slots (SF_HotbarPairs.lua), 10 seconds: a crowbar paired with a torch; its key's
--                    work (SF.equipPair) puts the crowbar in the main hand and the torch in the other, and again puts
--                    both away. Your hands and pairs are put back, the two items removed. Same log.
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_Powers"

local SFTest = SFTest
local writeTestLog = SFTest._writeTestLog

function SFTest.guard()
    local SFB = require "StyleFramework/SF_Block"
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    check(SFB.isBlockAbility("sf_block"), "sf_block is a block ability")
    local listed = false
    for _, a in ipairs(SFB.getAbilities()) do if a.id == "sf_block" then listed = true end end
    check(not listed, "it isn't among the abilities the window and tab list")
    check(not SFB.setAbilitySlot(p, 1, "sf_block"), "it can't go in a slot")
    local ok, why = SFB.useAbility(p, "sf_block")
    check(not ok and why == "UI_SF_Ability_GuardOnly", "SF.useAbility refuses it (" .. tostring(why) .. ")")
    local pickWas = SFB.getGuardAbilityId(p)
    check(SFB.setGuardAbility(p, "sf_block") and SFB.getGuardAbilityId(p) == "sf_block", "it can be the guard's pick")
    -- A katana in hand, chances at 100%, and a docile zombie with a crowbar's blow a tile in front.
    local inv = p:getInventory()
    local handWas, offWas = p:getPrimaryHandItem(), p:getSecondaryHandItem()
    local katana = inv:AddItem("Base.Katana")
    local crowbar = instanceItem("Base.Crowbar")
    p:setPrimaryHandItem(katana)
    p:setSecondaryHandItem(katana)
    SandboxVars.StyleFramework = SandboxVars.StyleFramework or {}
    local vars = SandboxVars.StyleFramework
    local was = { vars.BlockChanceMin, vars.BlockChanceMax, vars.BlockEndurance }
    vars.BlockChanceMin, vars.BlockChanceMax, vars.BlockEndurance = 100, 100, 3
    local stats = p:getStats()
    local endurance = stats:get(CharacterStat.ENDURANCE)
    stats:set(CharacterStat.ENDURANCE, 1)
    local f = p:getForwardDirection()
    local fx, fy = f:getX(), f:getY()
    local list = addZombiesInOutfit(math.floor(p:getX() + fx * 1.2), math.floor(p:getY() + fy * 1.2), p:getZ(), 1,
        "Generic01", 50)
    local zed = list and list:size() > 0 and list:get(0) or nil
    if zed then
        zed:setUseless(true)
        zed:setX(p:getX() + fx * 1.2)
        zed:setY(p:getY() + fy * 1.2)
        check(SFB.getActiveGuardAbility(p) and SFB.getActiveGuardAbility(p).id == "sf_block",
            "with a katana, the guard uses sf_block")
        local hit = { attacker = zed, target = p, weapon = crowbar, authority = true }
        check(SFB._Block.guardHit(hit) == nil, "guard down: the blow isn't blocked")
        SFB.setGuarding(p, true)
        check(SFB._Block.guardHit(hit) == true, "guard up: a blow from in front is blocked")
        check(math.abs(stats:get(CharacterStat.ENDURANCE) - 0.97) < 0.005,
            string.format("... for 3%% endurance (%.3f left)", stats:get(CharacterStat.ENDURANCE)))
        zed:setX(p:getX() - fx * 1.2)
        zed:setY(p:getY() - fy * 1.2)
        check(SFB._Block.guardHit(hit) == nil, "a blow from behind isn't")
        SFB.setGuarding(p, false)
        zed:removeFromWorld()
        zed:removeFromSquare()
    else
        lines[#lines + 1] = "skip couldn't spawn a zombie for the blows"
    end
    vars.BlockChanceMin, vars.BlockChanceMax, vars.BlockEndurance = was[1], was[2], was[3]
    stats:set(CharacterStat.ENDURANCE, endurance)
    p:setPrimaryHandItem(handWas)
    p:setSecondaryHandItem(offWas)
    inv:Remove(katana)
    SFB.setGuardAbility(p, pickWas)
    local summary = string.format("Style Framework guard: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
end

local function poseSteps(p, pair, check)
    for _, kind in ipairs(SF.POSE_KINDS) do
        local pose = SF["get" .. kind.name .. "Pose"](p, pair)
        check(pose == nil, kind.name .. ": stock by default (" .. tostring(pose and pose.id) .. ")")
    end
    check(SF.getHold(p) == pair, "what's held: " .. tostring(SF.getHold(p)))
    SF.setRestPose(p, "Base.Crowbar", "sf.rest_heavy")
    SF.setRestPose(p, pair, "sf.rest_1h")
    check(SF.getRestPose(p, pair).id == "sf.rest_1h" and SF.getRestPose(p, "Base.Crowbar").id == "sf.rest_heavy",
        "the pair and the crowbar alone have a pick each")
    SF.setRestPose(p, pair, SF.STOCK_POSE)
    check(SF.getRestPose(p, pair) == nil, "stock picked for the pair: not the crowbar's pick")
    SF.setRestPose(p, pair, "sf.rest_1h")
    SF.setWalkPose(p, pair, "sf.walk_bat")
    SF.guardPoseTick(p)
    if not p:isPlayerMoving() and not p:isSneaking() and not p:isAiming() then
        check(p:getVariableString("SFRestPose") == "sf.rest_1h", "standing: the rest pose shows")
    end
end

function SFTest.poses()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local inv = p:getInventory()
    local handWas, offWas = p:getPrimaryHandItem(), p:getSecondaryHandItem()
    local crowbar, torch = inv:AddItem("Base.Crowbar"), inv:AddItem("Base.Torch")
    local pair = "Base.Crowbar+Base.Torch"
    local picks = {}
    for _, kind in ipairs(SF.POSE_KINDS) do
        for _, hold in ipairs({ pair, "Base.Crowbar" }) do
            picks[#picks + 1] = { kind.name, hold, SF["get" .. kind.name .. "Pick"](p, hold) }
            SF["set" .. kind.name .. "Pose"](p, hold, nil)
        end
    end
    p:setPrimaryHandItem(crowbar)
    p:setSecondaryHandItem(torch)
    local function finish()
        for _, pick in ipairs(picks) do
            -- A pick from a mod that's gone can't be set again.
            local known = pick[3] == nil or pick[3] == SF.STOCK_POSE or SF["get" .. pick[1] .. "PoseInfo"](pick[3])
            SF["set" .. pick[1] .. "Pose"](p, pick[2], known and pick[3] or nil)
        end
        p:setPrimaryHandItem(handWas)
        p:setSecondaryHandItem(offWas)
        inv:Remove(crowbar)
        inv:Remove(torch)
        local summary = string.format("Style Framework poses: %d checks, %d failed", checks, fails)
        lines[#lines + 1] = summary
        print("[SFTest] " .. summary)
        writeTestLog(lines, true)
    end
    local ran, err = pcall(poseSteps, p, pair, check)
    if not ran then
        check(false, "error: " .. tostring(err))
        finish()
        return false
    end
    print("[SFTest] poses: now walk a few steps (not running, sneaking or aiming)")
    local started, tick = getTimestampMs(), nil
    tick = function()
        local shown = p:getVariableString("SFWalkPose") == "sf.walk_bat"
        if shown or getTimestampMs() - started > 15000 then
            Events.OnTick.Remove(tick)
            check(shown, "walking: the two-handed walk shows")
            finish()
        end
    end
    Events.OnTick.Add(tick)
    return fails == 0
end

local function contains(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

local function playerProgression(p)
    local md = p:getModData()
    md.StyleFramework = md.StyleFramework or {}
    md.StyleFramework.progression = md.StyleFramework.progression or {}
    return md.StyleFramework.progression
end

local function enhancementSteps(p, track, enh, check)
    local def = SF.getProgressionTrack(track)
    check(def ~= nil and def.thresholds[1] == 2 and def.thresholds[2] == 4,
        "the dev kit registers sfdev_track, slots at 2 and 4 points")
    check(contains(SF.findTracksForItem("Base.Katana"), track), "it's a track for the katana")
    local e = SF.getEnhancement(enh)
    check(e ~= nil and e.target == track, "sfdev_enh is registered for it")
    local ok, why = SF.equipEnhancement(p, track, 1, enh)
    check(not ok and why == "Slot not unlocked", "with no points, slot 1 is locked (" .. tostring(why) .. ")")
    local points, unlocked, newly = SF.addProgressionPoints(p, track, 2)
    check(points == 2 and unlocked == 1 and newly == 1, string.format(
        "2 points unlock slot 1 (points=%s unlocked=%s newly=%s)", tostring(points), tostring(unlocked),
        tostring(newly)))
    ok, why = SF.equipEnhancement(p, track, 1, enh)
    check(ok and SF.hasEnhancement(p, track, enh), "sfdev_enh equips in slot 1 (" .. tostring(why) .. ")")
    ok, why = SF.equipEnhancement(p, track, 2, enh)
    check(not ok and why == "Slot not unlocked", "slot 2 stays locked at 2 points (" .. tostring(why) .. ")")
    local listed = contains(SFDevKit.enhancements(), track .. ": points=2 unlocked=1 equipped=" .. enh)
    check(listed, "SFDevKit.enhancements() lists it: points=2 unlocked=1 equipped=sfdev_enh")
    ok, why = SF.unequipEnhancement(p, track, 1)
    check(ok and not SF.hasEnhancement(p, track, enh), "it unequips (" .. tostring(why) .. ")")
    ok = SF.unequipEnhancement(p, track, 1)
    check(not ok, "an empty slot can't be unequipped")
end

-- Dev: Spark's points through its real effect, and the enhancement's worth.
local function growthSteps(p, track, enh, check)
    SF.awardAbilityProgression(p, "sf_dev_spark")
    local points = SF.getProgression(p, track).points
    check(points == SF.progressionRate(), "a use of Dev: Spark gives its point (" .. tostring(points) .. ")")
    local later = SF.awardOnce(p, "sf_dev_spark")
    later()
    later()
    check(SF.getProgression(p, track).points == 2 * SF.progressionRate(), "work that lands later gives it once")
    SF._Progression.hit(p, "Base.Katana")
    check(SF.getProgression(p, track).points == 3 * SF.progressionRate(), "a katana's hit gives its point")
    SF.attackHit(p, p, p:getPrimaryHandItem())
    check(SF.getProgression(p, track).points == 3 * SF.progressionRate(), "no swing, no target: no point")
    SF.setProgressionPoints(p, track, 3, true)
    local spark = SF.getAbility("sf_dev_spark")
    local plain = SF.abilityCooldown(p, spark)
    SF.equipEnhancement(p, track, 1, enh)
    check(SF.getAbilityStat(p, "sf_dev_spark", "cooldown") == -50 and SF.abilityCooldown(p, spark) == plain / 2,
        "sfdev_enh halves Dev: Spark's cooldown")
end

function SFTest.enhancements()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local track, enh = "sfdev_track", "sfdev_enh"
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    -- The player's own state on the dev track is put back at the end, even if a step errors.
    local progression = playerProgression(p)
    local was = progression[track]
    progression[track] = nil
    local ran, err = pcall(enhancementSteps, p, track, enh, check)
    progression[track] = nil
    if ran then
        ran, err = pcall(growthSteps, p, track, enh, check)
    end
    progression[track] = was
    if not ran then check(false, "error: " .. tostring(err)) end
    local summary = string.format("Style Framework enhancements: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

local function progressSteps(p, view, check)
    local function rowOf(id)
        for i, item in ipairs(view.list.items) do
            if item.item.kind == "track" and item.item.id == id then return item.item, i end
        end
    end
    local ids = require("StyleFramework/SF_ProgressionView").tracksFor(p)
    local ability = SF.getActiveAbilityId(p)
    local first = SF.getProgressionTrack(ids[1])
    check(first ~= nil and (first.abilities or {})[ability] ~= nil,
        "the active ability's track comes first (" .. tostring(ability) .. ", " .. tostring(ids[1]) .. ")")
    check(rowOf(ids[1]).open == true, "its enhancements show")
    if ids[2] and not (SF.getProgressionTrack(ids[2]).abilities or {})[ability] then
        check(rowOf(ids[2]).open == false, "the next track is folded")
        view:onClick(rowOf(ids[2]))
        check(rowOf(ids[2]).open == true, "a click opens it")
        view:onClick(rowOf(ids[2]))
        check(rowOf(ids[2]).open == false, "and another folds it")
    end
end

function SFTest.progressWindow()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local ran, err = pcall(function()
        SF.openAbilitiesTab(p)
        local window = getPlayerInfoPanel(p:getPlayerNum())
        local page = window and window.sfStylePage
        check(page ~= nil, "the Styles tab opens")
        page:openProgression()
        local view = page.progressionView
        view.folds = {}
        view:refresh(true)
        progressSteps(p, view, check)
    end)
    if not ran then check(false, "error (have an ability with a track active): " .. tostring(err)) end
    local summary = string.format("Style Framework progress window: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

local BAR_SECONDS = 6

function SFTest.cooldownBar()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local slotted = false
    for slot = 1, SF.ABILITY_SLOTS do slotted = slotted or SF.getAbilitySlot(p, slot) ~= nil end
    local _, y, _, h, line = SF.cooldownBarBox(p)
    local ok = slotted and y - 1 >= line
    local result = not slotted and "FAIL put an ability in a slot first"
        or string.format("%s the bar (%.1f to %.1f) is under the text's line (%.1f)", ok and "ok  " or "FAIL", y - 1,
            y + h + 1, line)
    local summary = string.format("Style Framework cooldown bar: 1 checks, %d failed", ok and 0 or 1)
    print("[SFTest] " .. result)
    print("[SFTest] " .. summary)
    writeTestLog({ result, summary }, true)
    if not slotted then return false end

    local left, total = SF.abilityCooldownLeft, SF.abilityCooldown
    local ends = getTimestampMs() + BAR_SECONDS * 1000
    local function pretend() return math.max(0, (ends - getTimestampMs()) / 1000) end
    local function whole() return BAR_SECONDS end
    SF.abilityCooldownLeft, SF.abilityCooldown = pretend, whole
    HaloTextHelper.addGoodText(p, "Cooldown bar test")
    HaloTextHelper.addBadText(p, "A second line")
    local function finish()
        if getTimestampMs() < ends then return end
        Events.OnTick.Remove(finish)
        if SF.abilityCooldownLeft == pretend then SF.abilityCooldownLeft = left end
        if SF.abilityCooldown == whole then SF.abilityCooldown = total end
        print("[SFTest] cooldown bar: done")
    end
    Events.OnTick.Add(finish)
    return ok
end

local function pickerSteps(p, page, id, check)
    local picker = page.abilityPicker
    SF.setAbilitySlot(p, 1, id)
    page:openAbilities(1)
    check(picker.slotButtons == nil and picker.saveButton:isVisible() and picker.clearButton:isVisible()
        and picker.useButton ~= nil and picker.useButton:isVisible() and picker.cancelButton:isVisible(),
        "one button row: Save, Clear, Use, Cancel (no slot buttons under it)")
    local row = picker.saveButton:getY()
    check(picker.useButton:getY() == row and picker.cancelButton:getX() > picker.useButton:getX()
        and picker.useButton:getX() > picker.clearButton:getX(), "Use sits in the row, between Clear and Cancel")
    local top, picked = picker.list.items[1].item, picker.list.items[picker.list.selected]
    check(top.head == true and top.open == true and top.group == SF.getAbility(id).group,
        "its group is first and open (" .. tostring(top.group) .. ")")
    check(picked ~= nil and picked.item.ability ~= nil and picked.item.ability.id == id, id .. " is picked")
    picker:onSave()
    check(SF.getAbilitySlotId(p, 1) == id, "Save keeps it in the slot")
    page:openAbilities(1)
    picker:onClick(picker.list.items[1].item)
    check(picker.list.items[1].item.open == false, "a click folds the group")
    picker:onSave()
    check(SF.getAbilitySlotId(p, 1) == id, "Save keeps it with the group folded too")
    page:openAbilities(1)
    picker:onClear()
    check(SF.getAbilitySlotId(p, 1) == nil, "Clear empties the slot")
end

function SFTest.abilityPicker()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local was = {}
    for slot = 1, SF.ABILITY_SLOTS do was[slot] = SF.getAbilitySlotId(p, slot) end
    local known, page = SF.knownAbilities(p), nil
    local ran, err = pcall(function()
        check(#known >= 2, "two abilities are known")
        SF.openAbilitiesTab(p)
        local window = getPlayerInfoPanel(p:getPlayerNum())
        page = window and window.sfStylePage
        check(page ~= nil, "the Styles tab opens")
        pickerSteps(p, page, known[#known].id, check)
    end)
    -- Straight into the saved slots: setAbilitySlot refuses an ability that isn't available now.
    SF.setAbilitySlot(p, 1, nil)
    for slot = 1, SF.ABILITY_SLOTS do p:getModData().SFAbilities.slots[slot] = was[slot] end
    if not ran then check(false, "error: " .. tostring(err)) end
    if page then page:openAbilities(1) end
    local summary = string.format("Style Framework ability picker: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

-- A mastery on one of the game's own skills (the dev kit adds none), and a pose that opens with one. What's awarded is
-- caught before it reaches the player.
local function masterySteps(p, id, check)
    local perk = SF.getMasteryPerk(id)
    check(perk ~= nil, "the skill is found by its id")
    local level = SF.getMasteryLevel(p, id)
    check(level == p:getPerkLevel(perk), "its level is the player's (" .. tostring(level) .. ")")
    check(math.abs(SF.masteryScale(p, id, "power") - (1 + level * 0.1)) < 0.001, "the power scale follows it")
    check(SF.masteryScale(p, id, "nothing") == 1, "a scale it hasn't got is 1")
    check(SF.masteryForAbility("sf_dev_spark") == id, "masteryForAbility resolves Dev: Spark")
    local prevEff, raw = SF.getMasteryPowerLevel(p, id)
    if raw > 0 then
        local capped = SF.setMasteryPowerLevel(p, id, 0)
        check(capped == 0 and SF.getMasteryLevel(p, id) == 0 and SF.getRawMasteryLevel(p, id) == raw,
            "power slider caps effective level to 0 while raw stays " .. tostring(raw))
        local over = SF.setMasteryPowerLevel(p, id, 10)
        check(over == raw and SF.getMasteryLevel(p, id) == raw,
            "power slider clamps above skill level to " .. tostring(raw))
    else
        local over = SF.setMasteryPowerLevel(p, id, 5)
        check(over == 0 and SF.getMasteryLevel(p, id) == 0,
            "power slider clamps to 0 when raw skill level is 0")
    end
    SF.setMasteryPowerLevel(p, id, prevEff < raw and prevEff or nil)
    local asked, real = nil, addXp
    addXp = function(who, which, amount) asked = { who = who, which = which, amount = amount } end
    local ok, err = pcall(SF.awardAbilityProgression, p, "sf_dev_spark")
    addXp = real
    check(ok and asked ~= nil and asked.who == p and asked.which == perk and asked.amount == 20,
        "a use of Dev: Spark asks for its experience (" .. tostring(not ok and err or asked and asked.amount) .. ")")
    local hold = SF.getHold(p)
    local was = SF.getRestPick(p, hold)
    local open = SF.getRestPoseInfo("sf.dev_mastery")
    SFTest._masteryOpen = false
    SF.setRestPose(p, hold, "sf.dev_mastery")
    check(not SF.poseKnown(p, open) and SF.getRestPose(p, hold) ~= open, "a pose still to be earned isn't used")
    SFTest._masteryOpen = true
    check(hold == "empty" or SF.getRestPose(p, hold) == open, "once earned, it is")
    SF.setRestPose(p, hold, was)
end

function SFTest.mastery()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local id = "sf_dev_mastery"
    if not SF.getMastery(id) then
        SF.registerMastery{ id = id, perk = "Cooking", xp = 10, points = { sf_dev_spark = 2 },
            scales = { power = function(level) return 1 + level * 0.1 end } }
        SF.registerRestPose{ id = "sf.dev_mastery", clip = "Bob_Idle", name = "Dev: earned",
            known = function() return SFTest._masteryOpen == true end }
    end
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local ran, err = pcall(masterySteps, p, id, check)
    if not ran then check(false, "error: " .. tostring(err)) end
    local summary = string.format("Style Framework mastery: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

function SFTest.bisect()
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    require "StyleFramework/SF_Bisection"
    local B = SF._Bisection
    check(type(SF.registerBisection) == "function" and type(SF.bisect) == "function"
        and type(SF.severLimb) == "function" and type(SF.decapitate) == "function",
        "bisection API functions exposed (ZD bridge=" .. tostring(B.hasZD()) .. ")")
    check(type(B.chanceMultiplier()) == "number" and type(B.crawlChance(0.65)) == "number"
        and type(B.livingHeadChance()) == "number",
        string.format("bisection sandbox options readable (mult=%.2f crawl=%.2f npc=%s head=%.2f)",
            B.chanceMultiplier(), B.crawlChance(0.65), tostring(B.npcEnabled()), B.livingHeadChance()))
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_CAUTERIZED) ~= nil,
        "cauterized waist stump script loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_LOWER_CAUTERIZED) ~= nil,
        "cauterized lower-half stump script loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_BLOODY) ~= nil,
        "bloody waist stump script loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_LOWER_BLOODY) ~= nil,
        "bloody lower-half stump script loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_NECK_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_NECK_BLOODY) ~= nil,
        "decapitated neck stump scripts loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_HEAD_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_HEAD_BLOODY) ~= nil,
        "severed living head mask scripts loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_ARM_L_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_ARM_R_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_ARM_L_BLOODY) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_ARM_R_BLOODY) ~= nil,
        "standalone left/right arm stump scripts loaded")
    check(ScriptManager and ScriptManager.instance:FindItem(B.STUMP_LEG_L_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_LEG_R_CAUTERIZED) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_LEG_L_BLOODY) ~= nil
        and ScriptManager.instance:FindItem(B.STUMP_LEG_R_BLOODY) ~= nil,
        "standalone left/right leg stump scripts loaded")
    local summary = string.format("Style Framework bisection: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

-- Spawns a zombie 2 tiles ahead of the player and immediately bisects it so you can inspect the stump,
-- lower-body masking, masked lower-half corpse (with matching clothing), and crawling upper half on demand.
-- Usage in debug console: SFTest.spawnBisect()  (or SFTest.spawnBisect(false, true) for bloody)
function SFTest.spawnBisect(cauterize, crawl)
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return nil end
    require "StyleFramework/SF_Bisection"
    local dir = p:getForwardDirection()
    local dx = dir and dir:getX() or 1
    local dy = dir and dir:getY() or 0
    local tx = math.floor(p:getX() + dx * 2.2)
    local ty = math.floor(p:getY() + dy * 2.2)
    local tz = math.floor(p:getZ())
    local list = addZombiesInOutfit(tx, ty, tz, 1, "Generic01", 50)
    if not list or list:size() == 0 then
        print("[SFTest] failed to spawn zombie at " .. tx .. "," .. ty .. "," .. tz)
        return nil
    end
    local z = list:get(0)
    local caut = cauterize ~= false
    local doCrawl = crawl ~= false
    local preVis = z:getItemVisuals() and z:getItemVisuals():size() or -1
    local preWorn = z:getWornItems() and z:getWornItems():size() or -1
    local res = SF.bisect(z, { cauterize = caut, crawl = doCrawl })
    local postVis = z:getItemVisuals() and z:getItemVisuals():size() or -1
    local legWorn = res.legs and res.legs.getWornItems and res.legs:getWornItems() or nil
    local legWornList = {}
    if legWorn and legWorn.size then
        for i = 0, legWorn:size() - 1 do
            local wi = legWorn:get(i)
            local it = wi and wi.getItem and wi:getItem() or nil
            legWornList[#legWornList + 1] = tostring(wi and wi.getLocation and wi:getLocation())
                .. "=" .. tostring(it and it.getFullType and it:getFullType())
        end
    end
    local legSkin = res.legs and res.legs.getHumanVisual and res.legs:getHumanVisual()
        and res.legs:getHumanVisual():getSkinTexture() or "nil"
    print(string.format(
        "[SFTest] spawnBisect ok=%s cauterize=%s crawl=%s preVis=%d preWorn=%d postVis=%d legWorn=%d (%s) legSkin=%s at=%d,%d,%d",
        tostring(res.ok), tostring(caut), tostring(doCrawl), preVis, preWorn, postVis,
        #legWornList, table.concat(legWornList, ","), tostring(legSkin), tx, ty, tz))
    return z, res
end

-- Spawns a zombie 2 tiles ahead of the player and immediately decapitates it with a living snapping head.
-- Usage in debug console: SFTest.spawnDecap()  (or SFTest.spawnDecap(false, true) for bloody)
function SFTest.spawnDecap(cauterize, livingHead)
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return nil end
    require "StyleFramework/SF_Bisection"
    local dir = p:getForwardDirection()
    local dx = dir and dir:getX() or 1
    local dy = dir and dir:getY() or 0
    local tx = math.floor(p:getX() + dx * 2.2)
    local ty = math.floor(p:getY() + dy * 2.2)
    local tz = math.floor(p:getZ())
    local list = addZombiesInOutfit(tx, ty, tz, 1, "Generic01", 50)
    if not list or list:size() == 0 then
        print("[SFTest] failed to spawn zombie at " .. tx .. "," .. ty .. "," .. tz)
        return nil
    end
    local z = list:get(0)
    local caut = cauterize ~= false
    local live = livingHead ~= false
    local res = SF.decapitate(z, { cauterize = caut, livingHead = live, attacker = p })
    print(string.format("[SFTest] spawnDecap ok=%s cauterize=%s livingHead=%s at=%d,%d,%d",
        tostring(res.ok), tostring(caut), tostring(res.livingHead), tx, ty, tz))
    return z, res
end

-- SFTest.swings(): SF.registerSwing, 15 seconds. First a shove made the way Push Vehicle makes one (setDoShove, then
-- AttemptAttack): it must be heard as "shove". Then you have 15 seconds to aim and click once with a weapon in hand:
-- it must be heard as "attack". Same log, "swings: N checks, 0 failed".
local SWING_SECONDS = 15

function SFTest.swings()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, failed, heard = {}, 0, {}
    local function check(ok, what)
        if not ok then failed = failed + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. what
        print("[SFTest] swings: " .. lines[#lines])
    end
    SF.registerSwing("sftest_swings", function(character, weapon, kind)
        if character == p then
            heard[#heard + 1] = kind
            print("[SFTest] swings: heard kind=" .. kind .. " weapon=" .. tostring(weapon and weapon:getFullType()))
        end
    end)
    local function finish()
        SF.registerSwing("sftest_swings", function() end)
        local summary = string.format("swings: %d checks, %d failed", #lines, failed)
        print("[SFTest] " .. summary)
        lines[#lines + 1] = summary
        writeTestLog(lines, true)
    end

    p:setDoShove(true)
    p:AttemptAttack(0.0)
    local stage, shoveEnds, attackEnds = "shove", getTimestampMs() + 2000, nil
    local function watch()
        local now = getTimestampMs()
        if stage == "shove" and (#heard > 0 or now > shoveEnds) then
            check(heard[1] == "shove", "a shove made as Push Vehicle makes one is heard as a shove (heard "
                .. tostring(heard[1]) .. ")")
            check(#heard <= 1, "it is heard once")
            stage, heard, attackEnds = "attack", {}, now + SWING_SECONDS * 1000
            HaloTextHelper.addGoodText(p, "Aim and attack once")
        elseif stage == "attack" and (#heard > 0 or now > attackEnds) then
            check(heard[1] == "attack", "your attack is heard as an attack (heard " .. tostring(heard[1]) .. ")")
            Events.OnTick.Remove(watch)
            finish()
        end
    end
    Events.OnTick.Add(watch)
    return true
end

function SFTest.credit()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, failed = {}, 0
    local function check(ok, what)
        if not ok then failed = failed + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. what
        print("[SFTest] credit: " .. lines[#lines])
    end
    local inv, modData = p:getInventory(), p:getModData()
    local handWas, offWas, killsWas = p:getPrimaryHandItem(), p:getSecondaryHandItem(), p:getZombieKills()
    local crowbar = inv:AddItem("Base.Crowbar")
    p:setPrimaryHandItem(crowbar)
    p:setSecondaryHandItem(nil)
    local key = "Fav:" .. crowbar:getScriptItem():getDisplayName()
    local favWas = modData[key]
    check(SF.creditItem(p) == crowbar, "the crowbar in hand is the weapon credited")
    local f = p:getForwardDirection()
    local list = addZombiesInOutfit(math.floor(p:getX() + f:getX() * 1.5), math.floor(p:getY() + f:getY() * 1.5),
        p:getZ(), 1, "Generic01", 50)
    local zed = list and list:size() > 0 and list:get(0) or nil
    if zed then
        zed:setUseless(true)
        zed:setHealth(1)
        SF.damageCharacter(p, zed, 0.2, 0)
        check(p:getZombieKills() == killsWas and (modData[key] or 0) == (favWas or 0) + 1,
            "a strike that doesn't kill: one towards the crowbar, no kill")
        SF.damageCharacter(p, zed, 10, 0)
        check(zed:isDead() and p:getZombieKills() == killsWas + 1 and (modData[key] or 0) == (favWas or 0) + 2,
            "a killing one: counted in Zombies Killed (" .. tostring(p:getZombieKills() - killsWas) .. ")")
    else
        lines[#lines + 1] = "skip couldn't spawn a zombie"
    end
    p:setZombieKills(killsWas)
    modData[key] = favWas
    p:setPrimaryHandItem(handWas)
    p:setSecondaryHandItem(offWas)
    inv:Remove(crowbar)
    local summary = string.format("credit: %d checks, %d failed", #lines, failed)
    print("[SFTest] " .. summary)
    lines[#lines + 1] = summary
    writeTestLog(lines, true)
    return failed == 0
end

function SFTest.hotbarPair()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local lines, failed = {}, 0
    local function check(ok, what)
        if not ok then failed = failed + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. what
        print("[SFTest] hotbarPair: " .. lines[#lines])
    end
    local inv = p:getInventory()
    local handWas, offWas = p:getPrimaryHandItem(), p:getSecondaryHandItem()
    local crowbar, torch = inv:AddItem("Base.Crowbar"), inv:AddItem("Base.Torch")
    local saved = p:getModData().SFHotbarPairs
    p:setPrimaryHandItem(nil)
    p:setSecondaryHandItem(nil)
    check(SF.setHotbarPair(p, crowbar, torch) and SF.hotbarPartner(p, crowbar) == torch,
        "the crowbar pairs with the torch")
    check(SF.equipPair(p, crowbar), "its key's work is queued")
    local stage, untilMs = "equip", getTimestampMs() + 5000
    local function finish()
        p:getModData().SFHotbarPairs = saved
        p:setPrimaryHandItem(handWas)
        p:setSecondaryHandItem(offWas)
        inv:Remove(crowbar)
        inv:Remove(torch)
        local summary = string.format("hotbarPair: %d checks, %d failed", #lines, failed)
        print("[SFTest] " .. summary)
        lines[#lines + 1] = summary
        writeTestLog(lines, true)
    end
    local function watch()
        local now = getTimestampMs()
        local main, off = p:getPrimaryHandItem(), p:getSecondaryHandItem()
        if stage == "equip" and (main == crowbar and off == torch or now > untilMs) then
            check(main == crowbar and off == torch,
                "both in hand: the crowbar in the main hand, the torch in the other")
            SF.equipPair(p, crowbar)
            stage, untilMs = "away", now + 5000
        elseif stage == "away" and (not main and not off or now > untilMs) then
            check(not main and not off, "again: both put away")
            Events.OnTick.Remove(watch)
            finish()
        end
    end
    Events.OnTick.Add(watch)
    return true
end
