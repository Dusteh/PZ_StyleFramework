-- In-game tests of Style Framework's powers and the world around you (dev only); they extend SFTest
-- (dev/SF_DevKitTest.lua, loaded first) and add their results to its log (SFTest._writeTestLog).
--
--   SFTest.powers()  Powers (SF_Powers.lua), over about 3 s, standing in the open: two docile zombies spawned 2
--                    tiles east and west; the area around you holds both (a cone east only the east one, a power of
--                    the mind neither); a disarm takes a knife from the west one's hand; a push moves the east
--                    one at least a tile; the west one frozen is useless
--                    and thaws on time; a knockdown floors the east one; then any NPC within 8 tiles: frozen and
--                    thawed, its mod's way or the default. Results added to the same log.
--   SFTest.minds()   Calm, fleeing, Sense and reaching, over about 3 s: a docile zombie 3 tiles east is outlined by
--                    SF.sense through anything; SF.reachPoint toward it stops short of it or anything in between;
--                    then the nearest NPC within 8 tiles (if any) is calmed (and its hits stopped), then made to
--                    flee from you and checked further away. Results added to the same log.
--   SFTest.channel() Channels (SF_Channels.lua), over about 2 s, standing still: a dev-only channelled ability
--                    (sfdev_hold, 0.1 endurance a second) runs, ticks on both sides and costs its upkeep, then
--                    using it again ends it. Results added to the same log.
--   SFTest.bodies()  Pooled bodies (SF.bodyToken, SF.sameBody), at once: a docile zombie spawned 2 tiles east is the
--                    same body as its token; after the game's own IsoZombie:resetForReuse() it isn't, and a freeze
--                    kept on it is dropped; removed from the world it isn't either. Results added to the same log.
--   SFTest.corpses() Corpses (SF.corpsesInArea, SF.corpseById, SF.removeCorpse), at once, standing in the open:
--                    two corpses laid 2 and 3 tiles east (the game's debug createRandomDeadBody) are found nearest
--                    first, each has an id and is found again by it, a max of 1 gives the nearer, and removing the
--                    nearer takes it out of the world. The other is removed too. Results added to the same log.
--   SFTest.fading()  Fading items (SF_FadingItems.lua), at once, standing in the open: a pen dropped fading at your
--                    feet is fading, with its tooltip line; a wallet taken up off the floor isn't, nor once dropped
--                    again; the pen, its time put past, is removed as its square is looked at (and the next tick),
--                    and gone from the floor. The wallet is taken away after. Results added to the same log.
--   SFTest.spawns()  The dev kit's NPC spawners (SFDevKit.spawnKind), over up to 12 s: one NPC of each NPC mod
--                    (A-Life, Bandits, Echoes of Humanity, Knoxbound) spawned, and each found within 7 tiles as its
--                    kind; a mod that isn't loaded is skipped. Results added to the same log. They stay in the world.
local SFTest = SFTest
local writeTestLog = SFTest._writeTestLog

-- Powers ------------------------------------------------------------------------------------------------------------

function SFTest.powers()
    local SFP = require "StyleFramework/SF_Powers"
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local function spawn(dx)
        local list = addZombiesInOutfit(math.floor(p:getX() + dx), math.floor(p:getY()), p:getZ(), 1, "Generic01", 50)
        local z = list and list:size() > 0 and list:get(0) or nil
        if z then
            z:setUseless(true)
            z:setX(p:getX() + dx)
            z:setY(p:getY())
        end
        return z
    end
    local east, west = spawn(2), spawn(-2)
    if not east or not west then return print("[SFTest] powers: couldn't spawn the test zombies") end
    local function has(list, c) for _, o in ipairs(list) do if o == c then return true end end return false end
    local spawnAt = getTimestampMs()
    local started, startX, npc, npcFrozen = nil, nil, nil, nil
    local stage = 0
    local function startChecks()
        east:setUseless(false)
        west:setUseless(false)
        local x, y, z = p:getX(), p:getY(), p:getZ()
        local around = SFP.charactersInArea(x, y, z, 3, { except = p })
        check(has(around, east) and has(around, west) and not has(around, p), "the area around you holds both zombies")
        local cone = SFP.charactersInArea(x, y, z, 3, { except = p, cone = { 1, 0, 90 } })
        check(has(cone, east) and not has(cone, west), "a cone east holds only the east zombie")
        check(not has(SFP.charactersInArea(x, y, z, 3, { except = p, mindful = true }), east),
            "a power of the mind skips zombies")
        local knife = instanceItem("Base.KitchenKnife")
        west:setPrimaryHandItem(knife)
        check(SFP.disarm(west, p) == knife and west:getPrimaryHandItem() == nil,
            "a disarm takes the west zombie's knife")
        startX = east:getX()
        SFP.push(east, x, y, 2)
        check(SFP.applyStatus(west, "frozen", 1500) and west:isUseless(), "a frozen zombie is useless")
        SFP.forEachNpc(function(o) if not npc and o:DistTo(p) <= 8 then npc = o end end)
        npcFrozen = npc and SFP.applyStatus(npc, "frozen", 1500)
        started = getTimestampMs()
        stage = 1
    end
    local function tick()
        local now = getTimestampMs()
        if stage == 0 then
            -- Newly spawned zombies aren't in the world until the next update; freezing earlier triggers body_gone.
            if (not east:isExistInTheWorld() or not west:isExistInTheWorld()) and now - spawnAt < 1000 then return end
            startChecks()
        elseif stage == 1 and now - started >= 800 then
            check(east:getX() - startX >= 1,
                string.format("the push moved the east zombie %.1f tiles", east:getX() - startX))
            check(SFP.knockDown(east), "a knockdown floors the east zombie")
            stage = 2
        elseif stage == 2 and now - started >= 2200 then
            check(not west:isUseless() and not SFP.hasStatus(west, "frozen"), "the west zombie thawed on time")
            if npc then
                check(npcFrozen and not SFP.hasStatus(npc, "frozen"), "an NPC (" .. tostring(SFP.npcKind(npc))
                    .. ") was frozen and thawed")
            else
                lines[#lines + 1] = "skip NPC freeze: no NPC within 8 tiles"
            end
            for _, zed in ipairs({ east, west }) do zed:removeFromWorld() zed:removeFromSquare() end
            local summary = string.format("Style Framework powers: %d checks, %d failed", checks, fails)
            lines[#lines + 1] = summary
            print("[SFTest] " .. summary)
            writeTestLog(lines, true)
            Events.OnTick.Remove(tick)
        end
    end
    Events.OnTick.Add(tick)
end

-- Channels ----------------------------------------------------------------------------------------------------------

function SFTest.channel()
    local SFC = require "StyleFramework/SF_Channels"
    local p = getSpecificPlayer(0)
    if not SFC.getAbility("sfdev_hold") then
        SFC.registerAbility({ id = "sfdev_hold", group = "Dev kit", name = "Dev: Hold",
            known = function() return SFTest.holdKnown == true end, range = 3, cost = { endurance = 0 }, cooldown = 0,
            aim = function(c) return c, {} end,
            server = function(c, target, point, data) SFC.startChannel(c, "sfdev_hold", nil, data) end,
            show = function(c, target, point, data)
                if c:isLocalPlayer() then SFC.followChannel(c, "sfdev_hold", nil, data) end
            end })
        SFC.registerChannel("sfdev_hold", { maxSeconds = 10, endurancePerSecond = 0.1,
            tick = function() SFTest.holdTicks = (SFTest.holdTicks or 0) + 1 end,
            stop = function(c, target, data, why) SFTest.holdStopped = why end })
    end
    SFTest.holdKnown, SFTest.holdTicks, SFTest.holdStopped = true, 0, nil
    local stats = p:getStats()
    stats:set(CharacterStat.ENDURANCE, 1)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local ok, why = SFC.useAbility(p, "sfdev_hold")
    check(ok, "the channelled ability starts (" .. tostring(why) .. ")")
    local started = getTimestampMs()
    local function tick()
        if getTimestampMs() - started < 1500 then return end
        Events.OnTick.Remove(tick)
        check(SFC.isChanneling(p, "sfdev_hold") and (SFTest.holdTicks or 0) > 10, "it runs and ticks ("
            .. tostring(SFTest.holdTicks) .. " world ticks)")
        local left = stats:get(CharacterStat.ENDURANCE)
        check(left < 0.9 and left > 0.75,
            string.format("its upkeep was paid (endurance %.2f after 1.5 s at 0.1)", left))
        check(SFC.useAbility(p, "sfdev_hold") and not SFC.isChanneling(p, "sfdev_hold")
            and SFTest.holdStopped == "released",
            "using it again ends it (" .. tostring(SFTest.holdStopped) .. ")")
        SFTest.holdKnown = false
        local summary = string.format("Style Framework channel: %d checks, %d failed", checks, fails)
        lines[#lines + 1] = summary
        print("[SFTest] " .. summary)
        writeTestLog(lines, true)
    end
    Events.OnTick.Add(tick)
end

-- Corpses ----------------------------------------------------------------------------------------------------------

function SFTest.corpses()
    local SFP = require "StyleFramework/SF_Powers"
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local x, y, z = p:getX(), p:getY(), p:getZ()
    local function lay(dx)
        local square = getCell():getGridSquare(math.floor(x) + dx, math.floor(y), math.floor(z))
        return square and createRandomDeadBody and createRandomDeadBody(square, 0) or nil
    end
    local near, far = lay(2), lay(3)
    check(near ~= nil and far ~= nil, "two corpses laid 2 and 3 tiles east")
    if near and far then
        local found = SFP.corpsesInArea(x, y, z, 4.5, { sight = false })
        local iNear, iFar
        for i, b in ipairs(found) do
            if b == near then iNear = i elseif b == far then iFar = i end
        end
        check(iNear and iFar and iNear < iFar, "both found, the nearer first (" .. #found .. " corpses about)")
        local idNear, idFar = SFP.corpseId(near), SFP.corpseId(far)
        check(idNear ~= nil and idFar ~= nil and idNear ~= idFar, "each has its own id (" .. tostring(idNear) .. ", "
            .. tostring(idFar) .. ")")
        check(SFP.corpseById(far:getX(), far:getY(), z, idFar) == far, "the far one is found again by its id")
        local one = SFP.corpsesInArea(near:getX(), near:getY(), z, 0.9, { sight = false, max = 1 })
        check(one[1] == near and #one == 1, "a max of 1 gives the nearest")
        check(SFP.removeCorpse(near) and SFP.corpseById(near:getX(), near:getY(), z, idNear) == nil,
            "removing the nearer takes it out of the world")
        SFP.removeCorpse(far)
    end
    local summary = string.format("Style Framework corpses: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

-- Fading items ------------------------------------------------------------------------------------------------------

function SFTest.fading()
    local SFF = require "StyleFramework/SF_FadingItems"
    require "StyleFramework/SF_Powers"
    local F = SFF._Fading
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local square = p:getCurrentSquare()
    local function onFloor(item)
        local list = square:getWorldObjects()
        for i = 0, list:size() - 1 do
            if list:get(i):getItem() == item then return true end
        end
        return false
    end
    local pen, wallet = instanceItem("Base.Pen"), instanceItem("Base.Wallet")
    SFF.dropFading(square, pen, 0.3, 0.7, 0, { hours = 1 })
    SFF.dropFading(square, wallet, 0.6, 0.4, 0, { hours = 1 })
    check(onFloor(pen) and SFF.isFading(pen), "a pen dropped at your feet is fading")
    local tip = SFF._FadingTooltip
    if tip then
        tip.apply(pen)
        local text = pen:getTooltip() or ""
        check(text:find(getText("Tooltip_SF_Fading"), 1, true) ~= nil, "its tooltip says so (" .. text .. ")")
        check(not text:find("%d"), "and never when it'll go")
    end
    local lay = wallet:getWorldItem()
    SFF.takeFloorItem(p, lay)
    check(not onFloor(wallet) and not SFF.isFading(wallet), "the wallet, taken up, isn't fading")
    wallet:setWorldItem(lay) -- as the game's own pickup can leave it: still naming the spot it lay at
    check(not SFF.isFading(wallet), "nor while it still holds the world item it lay as")
    if tip then
        wallet:setTooltip(getText("Tooltip_SF_Fading"))
        tip.apply(wallet)
        check((wallet:getTooltip() or "") == "", "and its tooltip line comes off ("
            .. tostring(wallet:getTooltip()) .. ")")
    end
    wallet:setWorldItem(nil)
    square:AddWorldInventoryItem(wallet, 0.1, 0.9, 0)
    p:getInventory():Remove(wallet)
    check(onFloor(wallet) and not SFF.isFading(wallet), "nor once dropped again elsewhere")
    pen:getModData()[F.KEY].at = getGameTime():getWorldAgeHours() - 1
    F.load(square)
    F.tick()
    check(not onFloor(pen) and pen:getWorldItem() == nil, "the pen, past its time, is gone from the floor")
    check(wallet:getModData()[F.KEY] == nil and onFloor(wallet), "the wallet stays, its stamp gone")
    SFF.takeFloorItem(p, wallet:getWorldItem())
    p:getInventory():Remove(wallet)
    local summary = string.format("Style Framework fading: %d checks, %d failed", checks, fails)
    lines[#lines + 1] = summary
    print("[SFTest] " .. summary)
    writeTestLog(lines, true)
    return fails == 0
end

-- Minds, Sense, reaching --------------------------------------------------------------------------------------------

function SFTest.minds()
    local SFP = require "StyleFramework/SF_Powers"
    require "StyleFramework/SF_Sense"
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local list = addZombiesInOutfit(math.floor(p:getX() + 3), math.floor(p:getY()), p:getZ(), 1, "Generic01", 50)
    local zed = list and list:size() > 0 and list:get(0) or nil
    if zed then zed:setUseless(true) end
    local spawnAt = getTimestampMs()
    local started, npc, before = nil, nil, nil
    local function startChecks()
        if zed then
            check(SFP.sense(p, 6, 1500, { 0.6, 0.9, 1 }) >= 1, "Sense outlines the zombie 3 tiles east")
            local rx = SFP.reachPoint(p:getX(), p:getY(), p:getX() + 6, p:getY(), math.floor(p:getZ()))
            check(rx == nil or rx < p:getX() + 6, "reaching east stops short of 6 tiles or nothing is clear ("
                .. tostring(rx) .. ")")
        else
            lines[#lines + 1] = "skip Sense: couldn't spawn a zombie"
        end
        SFP.forEachNpc(function(o) if not npc and o:DistTo(p) <= 8 then npc = o end end)
        before = npc and npc:DistTo(p)
        if npc then
            check(SFP.applyStatus(npc, "calm", 1500, p) and SFP.hasStatus(npc, "calm"),
                "an NPC (" .. tostring(SFP.npcKind(npc)) .. ") is calmed")
            check(SFP.judgeHit({ attacker = npc, target = p, source = "sftest" }) == true,
                "a calm NPC's hit is stopped")
            SFP.clearStatus(npc, "calm")
            check(SFP.applyStatus(npc, "fleeing", 3000, p), "the NPC is made to flee")
        else
            lines[#lines + 1] = "skip calm and flee: no NPC within 8 tiles"
        end
        started = getTimestampMs()
    end
    local function tick()
        local now = getTimestampMs()
        if not started then
            -- Wait for the spawned zombie to enter the world so its square registers it before reachPoint.
            if zed and not zed:isExistInTheWorld() and now - spawnAt < 1000 then return end
            startChecks()
            return
        end
        if now - started < 2500 then return end
        Events.OnTick.Remove(tick)
        if npc then
            check(npc:isDead() or npc:DistTo(p) > before + 1
                or SFP.npcKind(npc) ~= "bandits" and not instanceof(npc, "IsoZombie"),
                string.format("the NPC moved away (%.1f -> %.1f tiles; only zombie-bodied NPCs are walked by default)",
                    before, npc:DistTo(p)))
            SFP.clearStatus(npc, "fleeing")
        end
        if zed then zed:removeFromWorld() zed:removeFromSquare() end
        local summary = string.format("Style Framework minds: %d checks, %d failed", checks, fails)
        lines[#lines + 1] = summary
        print("[SFTest] " .. summary)
        writeTestLog(lines, true)
    end
    Events.OnTick.Add(tick)
end

function SFTest.spawns()
    local lines, fails, checks = {}, 0, 0
    local function line(text)
        lines[#lines + 1] = text
        print("[SFTest] " .. text)
    end
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        line((ok and "ok   " or "FAIL ") .. message)
    end
    if not (SFDevKit and SFDevKit.spawnKind) then return print("[SFTest] spawns: the dev kit isn't loaded") end
    local waiting = {}
    for _, kind in ipairs({ "alife", "bandits", "echoes", "knoxbound" }) do
        local r, why = SFDevKit.spawnKind(kind)
        if r then
            waiting[kind] = true
        elseif tostring(why):find("isn't loaded") then
            line("skip " .. kind .. ": " .. tostring(why))
        else
            check(false, kind .. " spawns (" .. tostring(why) .. ")")
        end
    end
    local started = getTimestampMs()
    local function tick()
        local left = false
        for kind in pairs(waiting) do
            if SFDevKit.nearestOfKind(kind, SFDevKit.KIND_RANGE) then
                waiting[kind] = nil
                check(true, kind .. " NPC spawned within " .. SFDevKit.KIND_RANGE .. " tiles, seen as " .. kind)
            else
                left = true
            end
        end
        if left and getTimestampMs() - started < 12000 then return end
        Events.OnTick.Remove(tick)
        for kind in pairs(waiting) do
            check(false, kind .. " NPC within " .. SFDevKit.KIND_RANGE .. " tiles after 12 s")
        end
        local summary = string.format("Style Framework spawns: %d checks, %d failed", checks, fails)
        line(summary)
        writeTestLog(lines, true)
    end
    Events.OnTick.Add(tick)
end

function SFTest.bodies()
    local SFP = require "StyleFramework/SF_Powers"
    local p = getSpecificPlayer(0)
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then fails = fails + 1 end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
        print("[SFTest] " .. lines[#lines])
    end
    local function finish()
        local summary = string.format("Style Framework bodies: %d checks, %d failed", checks, fails)
        lines[#lines + 1] = summary
        print("[SFTest] " .. summary)
        writeTestLog(lines, true)
    end
    local list = addZombiesInOutfit(math.floor(p:getX() + 2), math.floor(p:getY()), p:getZ(), 1, "Generic01", 50)
    local zed = list and list:size() > 0 and list:get(0) or nil
    if not zed then
        print("[SFTest] bodies: couldn't spawn a zombie")
        return
    end
    zed:setUseless(true)
    -- A zombie just spawned may not be in the world until the game's next update: wait for it (1 s at most).
    local started = getTimestampMs()
    local function tick()
        local inWorld = zed:isExistInTheWorld()
        if not inWorld and getTimestampMs() - started < 1000 then return end
        Events.OnTick.Remove(tick)
        local token = SFP.bodyToken(zed)
        local md = zed:getModData()
        check(token ~= nil and SFP.sameBody(zed, token), string.format(
            "a body is the same one its token was taken from (in the world %s after %d ms, token %s, same mod data %s, "
                .. "stamp kept %s)", tostring(inWorld), getTimestampMs() - started, tostring(token ~= nil),
            tostring(token and md == token.md), tostring(token and md.SF_body == token.stamp)))
        SFP.applyStatus(zed, "frozen", 5000)
        -- -debug reports a Lua error even under pcall: ask whether the method is there first.
        local ok, err = false, "no IsoZombie.resetForReuse"
        if zed.resetForReuse then ok, err = pcall(function() zed:resetForReuse() end) end
        if ok then
            check(not SFP.sameBody(zed, token), "after the game's resetForReuse it's someone else")
            SFP._Powers.statusTick()
            check(not SFP.hasStatus(zed, "frozen"), "the freeze kept on it is dropped")
        else
            lines[#lines + 1] = "skip resetForReuse isn't reachable from Lua (" .. tostring(err) .. ")"
        end
        SFP.forgetCharacter(zed)
        local again = SFP.bodyToken(zed)
        zed:removeFromWorld()
        zed:removeFromSquare()
        check(not SFP.sameBody(zed, again), "a body removed from the world isn't the same one")
        finish()
    end
    Events.OnTick.Add(tick)
end
