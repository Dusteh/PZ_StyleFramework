-- Regression tests for the 5 in-game failures from #46 comment 2764:
--   1. dev/SF_DevKitTest.lua: aim held height check uses SF.aimHeight(player), not player:getZ()
--   2. dev/SF_DevKitTest.lua: Styles page has 5 + SF.ABILITY_SLOTS sections (attack/aim/guard/sneak/rest + HK)
--   3. dev/SF_DevKitTest.lua: ISButton enabled check uses :isEnabled() (PZ's .enable), not .enabled
--   4. dev/SF_DevKitTestWorld.lua: SFTest.powers() waits for spawned zombies' isExistInTheWorld() before freezing
--   5. dev/SF_DevKitTestWorld.lua + SF_Powers.lua: SFTest.minds() waits for spawned zombie's isExistInTheWorld()
--      and SF.reachPoint passes isFree(true) on non-starting squares so characters block reachPoint.
-- Loaded by tests/offline.lua (T: check, here).

local function pzButton(enabled)
    -- Matches real PZ ISButton: stores state in self.enable (NOT self.enabled) and exposes :isEnabled().
    local b = { enable = enabled == true }
    function b:isEnabled() return self.enable == true end
    return b
end

local function makeList(items)
    return {
        size = function() return #items end,
        get = function(_, i) return items[i + 1] end,
    }
end

local function hasLine(lines, sub)
    for _, l in ipairs(lines) do
        if l:find(sub, 1, true) then return true end
    end
    return false
end

local function makePlayer(aimZ)
    local aiming = false
    local md = { SFAbilities = { slots = {} } }
    local stats = { vals = { endurance = 1, fatigue = 0 } }
    function stats:get(k) return self.vals[k] or 0 end
    function stats:set(k, v) self.vals[k] = v end
    function stats:remove(k, v) self.vals[k] = (self.vals[k] or 0) - v end
    function stats:add(k, v) self.vals[k] = (self.vals[k] or 0) + v end
    local inv = {}
    function inv:AddItem(ft) return { fullType = ft, getBodyLocation = function() return "Ring" end } end
    function inv:Remove() end
    local p = {}
    function p:getX() return 100.5 end
    function p:getY() return 200.5 end
    function p:getZ() return 0 end
    function p:getAimOriginPosZ() return aimZ end
    function p:isAiming() return aiming end
    function p:setIsAiming(v) aiming = v == true end
    function p:getJoypadBind() return -1 end
    function p:getForwardDirection() return { getX = function() return 1 end, getY = function() return 0 end } end
    function p:getModData() return md end
    function p:getStats() return stats end
    function p:getInventory() return inv end
    function p:getPrimaryHandItem() return nil end
    function p:getSecondaryHandItem() return nil end
    function p:getWornItem() return nil end
    function p:setWornItem() end
    function p:removeWornItem() end
    function p:getVariableString() return "" end
    function p:getVariableBoolean() return false end
    function p:DistTo() return 99 end
    return p
end

local function makeRunSF(aimZ)
    local spark = { id = "sf_dev_spark", name = "Dev: Spark" }
    local slots = {}
    local usedOnce = false
    local sf = {
        SLOTS = { "primary", "secondary", "both" },
        VARIABLES = { primary = "SFPrimaryStyle", secondary = "SFSecondaryStyle", both = "SFBothStyle" },
        ABILITY_SLOTS = 2,
    }
    function sf.getStyles() return {} end
    function sf.getLayers() return {} end
    function sf.getMoves() return {} end
    function sf.getGuardPoses() return {} end
    function sf.getActive() return nil end
    function sf.readLoadout() return {} end
    function sf.gripsFor() return {} end
    function sf.compile() return function() return true end end
    function sf.catalogue() return {} end
    function sf.getCombo() return {} end
    function sf.setCombo() end
    function sf.registerStyle() end
    function sf.acceptItems() end
    function sf.accepts() return true end
    function sf.getStyle() return nil end
    function sf.getNextMove() return "" end
    function sf.getLoadout()
        return {
            worn = {},
            signature = "sig",
            slots = { primary = { live = true }, secondary = { live = true }, both = { live = false } },
        }
    end
    function sf.refresh() end
    function sf.getActiveStyle() return nil end
    function sf.getAbility(id) return id == "sf_dev_spark" and spark or nil end
    function sf.getAbilitySlotId(_, s) return slots[s] end
    function sf.setAbilitySlot(_, s, id) slots[s] = id return true end
    function sf.getAbilitySlot(_, s) return slots[s] == "sf_dev_spark" and spark or nil end
    function sf.abilitySlotKeyName() return "," end
    function sf.aimHeight(c) return c:getAimOriginPosZ() or aimZ end
    function sf.abilityAimPoint(c, range)
        if c:isAiming() then
            local ok, wx, wy = pcall(ISCoordConversion.ToWorld, getMouseXScaled(), getMouseYScaled(),
                sf.aimHeight(c))
            if ok and wx and wy then return { x = wx, y = wy, z = 0, aimed = true } end
        end
        local d = c:getForwardDirection()
        return { x = c:getX() + d:getX() * range, y = c:getY() + d:getY() * range, z = 0, aimed = c:isAiming() }
    end
    function sf.abilityCooldownLeft() return usedOnce and 2 or 0 end
    function sf.useAbilitySlot(c, s)
        if s ~= 1 then return false, "bad_slot" end
        if usedOnce then return false, "UI_SF_Ability_Recharging" end
        usedOnce = true
        c:getStats():set("endurance", 0.99)
        SFDevKit.charge = SFDevKit.charge - 1
        SFDevKit.sparks[#SFDevKit.sparks + 1] = true
        return true
    end
    function sf.openAbilitiesTab() return true end
    function sf.npcDamageScale() return 1 end
    return sf
end

local function makeStylePage(slots)
    local buttons = {
        attack = { ability = pzButton(false), chain = pzButton(true) },
        aim = { ability = pzButton(false), chain = pzButton(true) },
        guard = { ability = pzButton(true), chain = pzButton(true) },
        sneak = { ability = pzButton(false), chain = pzButton(true) },
        rest = { ability = pzButton(false), chain = pzButton(true) },
    }
    for i = 1, slots do
        buttons["hk" .. i] = { ability = pzButton(true), chain = pzButton(false) }
    end
    local page = { view = "abilities", mainButtons = buttons, abilityPicker = { slot = nil } }
    function page:setView(v) self.view = v end
    function page:openAbilities(s) self.view = "abilities" self.abilityPicker.slot = s end
    return page
end

local function testDevKitRunChecks(check, here, restore)
    local captured = {}
    local aimZ = 0.5
    local sf = makeRunSF(aimZ)
    local page = makeStylePage(sf.ABILITY_SLOTS)
    local player = makePlayer(aimZ)
    local toWorldFail = false

    restore.setGlobal("print", function(s) captured[#captured + 1] = tostring(s) end)
    restore.setGlobal("getSpecificPlayer", function() return player end)
    restore.setGlobal("getMouseXScaled", function() return 400 end)
    restore.setGlobal("getMouseYScaled", function() return 300 end)
    restore.setGlobal("ISCoordConversion", {
        ToWorld = function(mx, my, z)
            if toWorldFail then error("no coord conversion") end
            -- Distinct world coordinates for floor z=0 vs chest height z=0.5.
            return mx * 0.1 + z * 2, my * 0.1 + z * 2
        end,
    })
    restore.setGlobal("CharacterStat", { ENDURANCE = "endurance", FATIGUE = "fatigue" })
    restore.setGlobal("getScriptManager", function()
        return { FindItem = function(_, k) return { getDisplayName = function() return k end } end }
    end)
    restore.setGlobal("getPlayerInfoPanel", function() return { sfStylePage = page } end)
    restore.setGlobal("SFDevKit", { CHARGE = 3, charge = 3, sparks = {} })
    restore.setGlobal("getModStorage", nil)
    restore.setGlobal("getFileWriter", function() return nil end)
    restore.setGlobal("getCore", function() return { getOptionFontSize = function() return 1 end } end)
    restore.setGlobal("SandboxVars", { StyleFramework = { NpcDamageFromPlayers = 100 } })
    restore.setGlobal("instanceof", function() return false end)
    restore.setGlobal("instanceItem", function() return nil end)
    restore.setGlobal("getCell", function() return { getZombieList = function() return makeList({}) end } end)
    restore.setGlobal("SFTest", nil)
    restore.setLoaded("StyleFramework/SF_Attacks", sf)
    restore.setLoaded("StyleFramework/SF_Abilities", sf)
    restore.setLoaded("StyleFramework/SF_Match", sf)

    dofile(here .. "/dev/SF_DevKitTest.lua")
    SFTest.run()

    check(hasLine(captured, "ok   aim held: the mouse cursor"),
        "devkit reg 1: aim held matches ISCoordConversion.ToWorld at SF.aimHeight(player)")
    check(not hasLine(captured, "FAIL aim held:"),
        "devkit reg 1: no FAIL on aim held when chest z differs from floor z")
    check(hasLine(captured, "ok   the Styles page has a section per input"),
        "devkit reg 2: Styles page accepts 5 + ABILITY_SLOTS sections (with aim)")
    check(hasLine(captured, "ok   the guard ability opens the block pick; HK chains are placeholders"),
        "devkit reg 3: guard/hk1 check uses ISButton:isEnabled() instead of .enabled")

    -- Failure edge case: if ISCoordConversion.ToWorld fails, aim held must report FAIL.
    captured = {}
    toWorldFail = true
    SFTest.run()
    check(hasLine(captured, "FAIL aim held:"),
        "devkit reg 1 edge: aim held fails when cursor-to-world conversion errors")
end

local function makeDeferredZombie(x, y)
    local z = { x = x, y = y, z = 0, useless = false, inWorld = false, removed = false, md = {}, hand = nil }
    function z:getX() return self.x end
    function z:getY() return self.y end
    function z:getZ() return self.z end
    function z:setX(v) self.x = v end
    function z:setY(v) self.y = v end
    function z:setUseless(v) self.useless = v == true end
    function z:isUseless() return self.useless end
    function z:isExistInTheWorld() return self.inWorld and not self.removed end
    function z:isDead() return false end
    function z:getModData() return self.md end
    function z:setPrimaryHandItem(item) self.hand = item end
    function z:getPrimaryHandItem() return self.hand end
    function z:removeFromWorld() self.removed = true end
    function z:removeFromSquare() end
    return z
end

local function testDevKitPowersWait(check, here, restore)
    local captured = {}
    local now = 1000
    local tickFns = {}
    local spawned = {}
    local frozenTarget, frozenUntil = nil, nil
    local bodyGoneDropped = false

    local function sameBody(target)
        return target and target:isExistInTheWorld()
    end

    local function statusTick()
        if not frozenTarget then return end
        if not sameBody(frozenTarget) then
            -- Mirrors SF_Statuses.lua: body_gone drops status without unfreezing isUseless().
            frozenTarget, frozenUntil = nil, nil
            bodyGoneDropped = true
        elseif now >= frozenUntil then
            frozenTarget:setUseless(false)
            frozenTarget, frozenUntil = nil, nil
        end
    end

    local sfp = {}
    function sfp.charactersInArea(_, _, _, _, opts)
        if opts and opts.mindful then return {} end
        if opts and opts.cone then return { spawned[1] } end
        return { spawned[1], spawned[2] }
    end
    function sfp.disarm(target)
        local item = target:getPrimaryHandItem()
        target:setPrimaryHandItem(nil)
        return item
    end
    function sfp.push(target, _, _, tiles) target:setX(target:getX() + tiles) return true end
    function sfp.knockDown() return true end
    function sfp.forEachNpc() end
    function sfp.applyStatus(target, name, ms)
        if name ~= "frozen" then return false end
        target:setUseless(true)
        frozenTarget, frozenUntil = target, now + ms
        return true
    end
    function sfp.hasStatus(target, name)
        return name == "frozen" and frozenTarget == target
    end

    local player = makePlayer(0.5)
    restore.setGlobal("print", function(s) captured[#captured + 1] = tostring(s) end)
    restore.setGlobal("getSpecificPlayer", function() return player end)
    restore.setGlobal("getTimestampMs", function() return now end)
    restore.setGlobal("instanceItem", function(ft) return { fullType = ft } end)
    restore.setGlobal("addZombiesInOutfit", function(x, y)
        local z = makeDeferredZombie(x, y)
        spawned[#spawned + 1] = z
        return makeList({ z })
    end)
    restore.setGlobal("Events", {
        OnTick = {
            Add = function(fn) tickFns[#tickFns + 1] = fn end,
            Remove = function(fn)
                for i = #tickFns, 1, -1 do
                    if tickFns[i] == fn then table.remove(tickFns, i) end
                end
            end,
        },
    })
    restore.setGlobal("SFTest", { _writeTestLog = function() end })
    restore.setLoaded("StyleFramework/SF_Powers", sfp)

    dofile(here .. "/dev/SF_DevKitTestWorld.lua")
    SFTest.powers()

    local function step(dt)
        now = now + dt
        statusTick()
        local copy = {}
        for i, fn in ipairs(tickFns) do copy[i] = fn end
        for _, fn in ipairs(copy) do fn() end
    end

    -- First tick: zombies are still not in the world (PZ spawns them on next update).
    step(15)
    check(not bodyGoneDropped, "devkit reg 4: powers does not freeze before zombies enter the world")
    -- Second tick: both zombies enter the world; powers now runs and freezes west.
    spawned[1].inWorld = true
    spawned[2].inWorld = true
    step(15)
    step(850)
    step(1500)

    check(not bodyGoneDropped, "devkit reg 4: frozen status is not dropped as body_gone")
    check(hasLine(captured, "ok   the west zombie thawed on time"),
        "devkit reg 4: west zombie thaws cleanly after waiting for isExistInTheWorld()")
    check(#tickFns == 0, "devkit reg 4: OnTick handler removed when powers finishes")
end

local function testDevKitMindsWait(check, here, restore)
    local captured = {}
    local now = 1000
    local tickFns = {}
    local zed = nil
    local reachSawInWorld = false

    local sfp = {}
    function sfp.sense() return zed and zed:isExistInTheWorld() and 1 or 0 end
    function sfp.reachPoint(x0, y0, x1)
        if zed and zed:isExistInTheWorld() then
            reachSawInWorld = true
            return x0 + 2.75, y0
        end
        return x1, y0
    end
    function sfp.forEachNpc() end

    local player = makePlayer(0.5)
    restore.setGlobal("print", function(s) captured[#captured + 1] = tostring(s) end)
    restore.setGlobal("getSpecificPlayer", function() return player end)
    restore.setGlobal("getTimestampMs", function() return now end)
    restore.setGlobal("addZombiesInOutfit", function(x, y)
        zed = makeDeferredZombie(x, y)
        return makeList({ zed })
    end)
    restore.setGlobal("Events", {
        OnTick = {
            Add = function(fn) tickFns[#tickFns + 1] = fn end,
            Remove = function(fn)
                for i = #tickFns, 1, -1 do
                    if tickFns[i] == fn then table.remove(tickFns, i) end
                end
            end,
        },
    })
    restore.setGlobal("SFTest", { _writeTestLog = function() end })
    restore.setLoaded("StyleFramework/SF_Powers", sfp)
    restore.setLoaded("StyleFramework/SF_Sense", sfp)

    dofile(here .. "/dev/SF_DevKitTestWorld.lua")
    SFTest.minds()

    local function step(dt)
        now = now + dt
        local copy = {}
        for i, fn in ipairs(tickFns) do copy[i] = fn end
        for _, fn in ipairs(copy) do fn() end
    end

    -- Tick 1: zed not yet in the world.
    step(15)
    -- Tick 2: zed enters the world; minds runs sense and reachPoint now.
    zed.inWorld = true
    step(15)
    step(2600)

    check(reachSawInWorld, "devkit reg 5: minds waits for zed:isExistInTheWorld() before calling reachPoint")
    check(hasLine(captured, "ok   reaching east stops short of 6 tiles"),
        "devkit reg 5: reaching east stops short of 6 tiles passes once zed is in the world")
    check(#tickFns == 0, "devkit reg 5: OnTick handler removed when minds finishes")
end

return function(T)
    local check, here = T.check, T.here
    local function runIsolated(fn)
        local savedG, savedL = {}, {}
        local sentinel = {}
        local restore = {
            setGlobal = function(k, v)
                if savedG[k] == nil then savedG[k] = _G[k] == nil and sentinel or _G[k] end
                _G[k] = v
            end,
            setLoaded = function(k, v)
                if savedL[k] == nil then savedL[k] = package.loaded[k] == nil and sentinel or package.loaded[k] end
                package.loaded[k] = v
            end,
        }
        local ok, err = pcall(fn, check, here, restore)
        for k, v in pairs(savedG) do _G[k] = v == sentinel and nil or v end
        for k, v in pairs(savedL) do package.loaded[k] = v == sentinel and nil or v end
        if not ok then error(err, 0) end
    end

    runIsolated(testDevKitRunChecks)
    runIsolated(testDevKitPowersWait)
    runIsolated(testDevKitMindsWait)
end
