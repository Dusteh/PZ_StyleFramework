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
--                    unequips. Your state on sfdev_track is put back. Results added to the same log, ending with
--                    "enhancements: N checks, 0 failed".
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"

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
    progression[track] = was
    if not ran then check(false, "error: " .. tostring(err)) end
    local summary = string.format("Style Framework enhancements: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end
