-- In-game tests of Style Framework's rituals (SF_Rituals.lua, client SF_RitualUI.lua; dev only); they extend SFTest
-- (dev/SF_DevKitTest.lua, loaded first) and add their results to its log (SFTest._writeTestLog). Single player,
-- standing in the open. The test site is a vanilla tile (a cemetery cairn), so no mod's buildable is needed.
--
--   SFTest.rituals()     At once: a dev circle placed 2 tiles east is found as a ritual site (and nearby), the boon
--                        ritual (one pencil) is ready, is performed, takes the pencil and the circle, grants its
--                        boon (counted in SF.getAbilityStat's cost) and sets its cooldown, which then refuses it;
--                        the world ritual, at a second circle it doesn't use up, leaves a sanctuary zone found
--                        there; the ritual window opens and closes; at a dev shrine (a vanilla tile) its rare rite
--                        shows in the shrine window as Rare rites, is performed and leaves the shrine standing.
--                        Everything it made is taken away after. (The multi-tile circle is checked offline until
--                        Awakened's circle tiles exist.)
--   SFTest.ritualSite()  Places a dev circle 2 tiles east and gives 3 pencils, to try the window by hand (E or
--                        right-click it). SFTest.ritualSite(true) clears the dev boon and cooldowns first.
local SF = require "StyleFramework/SF_Rituals"
local SFTest = SFTest
local writeTestLog = SFTest._writeTestLog

local SITE, SPRITE = "sfdev_circle", "location_community_cemetary_01_30"
local SHRINE, SHRINE_SPRITE = "sfdev_shrine", "camping_01_6"

local function registerDev()
    if SF.getRitualSite(SITE) then
        return
    end
    SF.registerRitualSite(SITE, { name = "Dev Circle", sprites = { SPRITE } })
    SF.registerBoon("sfdev_focus", { name = "Dev Focus", description = "Abilities cost half", stats = { cost = -50 } })
    SF.registerRitual("sfdev_rite", {
        sites = SITE, name = "Dev Rite", description = "A test boon ritual: one pencil, Dev Focus for an hour.",
        offerings = { { type = "Base.Pencil", count = 1 } }, castSeconds = 2, cooldownHours = 1,
        boon = { id = "sfdev_focus", hours = 1 },
    })
    SF.registerRitual("sfdev_ward", {
        sites = SITE, name = "Dev Ward", description = "A test world ritual: a sanctuary for six minutes.",
        castSeconds = 2, consumeSite = false,
        perform = function(_, ctx)
            ctx.data.zone = SF.addRitualZone{ kind = "sf_sanctuary", x = ctx.x, y = ctx.y, z = ctx.z,
                radius = 5, hours = 0.1 }
        end,
    })
    SF.registerShrine(SHRINE, { name = "Dev Shrine", sprites = { SHRINE_SPRITE }, actions = {} })
    SF.registerRitualSite("sfdev_shrine_rites", { shrine = SHRINE })
    SF.registerRitual("sfdev_rare", { sites = "sfdev_shrine_rites", name = "Dev Rare Rite",
        description = "A test rare rite: nothing offered, nothing used up.", castSeconds = 2 })
end

-- A dev circle (or another tile) dx tiles east of the player: the object, or nil.
local function placeCircle(p, dx, sprite)
    local square = getCell():getGridSquare(math.floor(p:getX()) + dx, math.floor(p:getY()), math.floor(p:getZ()))
    if not square then
        return nil
    end
    local obj = IsoObject.new(getCell(), square, sprite or SPRITE)
    square:AddTileObject(obj)
    return obj
end

local function removeObject(obj)
    local square = obj and obj:getSquare()
    if square then
        square:transmitRemoveItemFromSquare(obj)
    end
end

local function forget(p)
    SF.clearBoon(p, "sfdev_focus")
    local r = SF._Rituals.record(p, false)
    if r then
        r.cd.sfdev_rite, r.cd.sfdev_ward = nil, nil
    end
end

function SFTest.rituals()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    registerDev()
    forget(p)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
        return ok
    end
    local inv = p:getInventory()
    local circle = placeCircle(p, 2)
    if check(circle ~= nil, "a dev circle is placed 2 tiles east") then
        local site = SF.getRitualSiteForObject(circle)
        check(site ~= nil and site.id == SITE, "it is a ritual site")
        local found = SF.findNearbyRitualSite(p, 3)
        check(found == circle, "and the nearby one")
        local pencils = inv:getCountTypeRecurse("Base.Pencil")
        local ok, reason = SF.canPerformRitual(p, "sfdev_rite", circle)
        if pencils == 0 then
            check(not ok and reason == "UI_SF_Ritual_Missing",
                "with no pencil the rite is refused: " .. tostring(reason))
            inv:AddItem("Base.Pencil")
            pencils = 1
        end
        ok, reason = SF.canPerformRitual(p, "sfdev_rite", circle)
        check(ok, "with a pencil it is ready (" .. tostring(reason) .. ")")
        local before = SF.getAbilityStat(p, "sfdev_none", "cost")
        SF.performRitual(p, "sfdev_rite", circle)
        check(inv:getCountTypeRecurse("Base.Pencil") == pencils - 1, "the pencil is taken")
        check(circle:getSquare() == nil, "the circle is used up")
        check(SF.hasBoon(p, "sfdev_focus") and SF.boonHoursLeft(p, "sfdev_focus") > 0, "Dev Focus is on ("
            .. string.format("%.2f", SF.boonHoursLeft(p, "sfdev_focus")) .. " h)")
        check(SF.getAbilityStat(p, "sfdev_none", "cost") == before - 50, "and counts in an ability's cost stat")
        check(SF.ritualCooldownLeft(p, "sfdev_rite") > 0, "the rite's cooldown is set")
        local second = placeCircle(p, 2)
        inv:AddItem("Base.Pencil")
        ok, reason = SF.canPerformRitual(p, "sfdev_rite", second)
        check(not ok and reason == "UI_SF_Ritual_Cooldown", "the cooldown refuses it again")
        SF.performRitual(p, "sfdev_ward", second)
        check(second:getSquare() ~= nil, "the ward leaves its circle")
        local zones = SF.ritualZonesAt(second:getX() + 0.5, second:getY() + 0.5, second:getZ())
        check(#zones >= 1 and zones[1].kind == "sf_sanctuary", "and a sanctuary zone there")
        for _, zone in ipairs(zones) do SF.removeRitualZone(zone.id) end
        local win = SF.openRitualUI(p, second)
        check(win ~= nil, "the ritual window opens")
        if win then win:close() end
        removeObject(second)
        local shrine = placeCircle(p, -2, SHRINE_SPRITE)
        if check(shrine ~= nil, "a dev shrine is placed 2 tiles west") then
            local rites = SF.getRitualSiteForObject(shrine)
            check(rites ~= nil and rites.id == "sfdev_shrine_rites", "its rare rites are found by the shrine's tile")
            local act = SF._ShrineUI and SF._ShrineUI.ritesAction(p, SF.getShrine(SHRINE))
            check(act ~= nil and act.kind == "rites", "the shrine window offers Rare rites")
            SF.performRitual(p, "sfdev_rare", shrine)
            check(shrine:getSquare() ~= nil, "the rare rite leaves the shrine standing")
            removeObject(shrine)
        end
        local extra = inv:getFirstTypeRecurse("Base.Pencil")
        if extra then inv:Remove(extra) end
    end
    forget(p)
    local summary = string.format("Style Framework rituals: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

function SFTest.ritualSite(clear)
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    registerDev()
    if clear then forget(p) end
    local obj = placeCircle(p, 2)
    for _ = 1, 3 do p:getInventory():AddItem("Base.Pencil") end
    print("[SFTest] ritualSite: " .. (obj and "a dev circle 2 tiles east, and 3 pencils" or "no square to place on"))
    return obj ~= nil
end
