-- In-game tests of Style Framework (dev only). The offline tests (tests/offline.lua) stub the game; these check
-- what only the real game can: its registries, body location ids, the loadout of a real player, and the
-- variables on a real character.
--
--   SFTest.run()     results in ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkTests.log (the game's mod storage;
--                    ~/Zomboid/Lua/StyleFrameworkTests.log when mod storage is unavailable or refuses the file) and
--                    the console. Every SFTest.* run that logs prints "[SFTest] log: <path>" with where it went.
--
-- Abilities (with the dev kit's Dev: Spark, SF_DevKit.lua): slotting, the slot's use, its costs (endurance and the
-- dev charge) and cooldown, the projectile aim with the aim held (the mouse cursor) and not (straight ahead), the
-- character window's Abilities tab, and NPCs within 10 tiles as effect targets (their NPC id there and back).
-- Cursor targeting (SF.characterUnderCursor): the mouse reading pointed at the feet, then the chest, of the nearest
-- zombie or NPC within 10 tiles (from its screen position, ISCoordConversion.ToScreen at the zoom) finds it.
--
-- SFTest.powers(), minds(), channel(), spawns() and bodies() are in SF_DevKitTestWorld.lua; SFTest.guard() and
-- enhancements() in SF_DevKitTestCombat.lua. Both load after this file and log through SFTest._writeTestLog.
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"
local Match = require "StyleFramework/SF_Match"

SFTest = {}

-- Mod ID from StyleFramework/Contents/mods/StyleFramework/42/mod.info; mod storage is Zomboid/mod_storage/<mod ID>/.
local MOD_ID = "StyleFramework"
local LOG_NAME = "StyleFrameworkTests.log"

-- The log writer, its destination ("mod_storage" or "lua") and the ModStorage used; nil when nothing can write.
-- skipStorage goes straight to getFileWriter.
local function openTestLog(append, skipStorage)
    if getModStorage and not skipStorage then
        local okS, storage = pcall(getModStorage)
        if okS and storage then
            local fn = append and storage.appender or storage.writer
            local okW, w = pcall(fn, storage, LOG_NAME)
            if okW and w then return w, "mod_storage", storage end
        end
    end
    local ok, w = pcall(getFileWriter, LOG_NAME, true, append and true or false)
    if ok and w then return w, "lua" end
    return nil
end
SFTest._openTestLog = openTestLog

local function writeLines(writer, lines)
    for _, line in ipairs(lines) do writer:write(line .. "\n") end
    writer:close()
end

-- Writes lines to the test log, confirms mod storage kept the file (else falls back to getFileWriter), and prints
-- one "[SFTest] log: <path>" line with where it went.
local function writeTestLog(lines, append)
    local writer, dest, storage = openTestLog(append)
    if writer and dest == "mod_storage" then
        writeLines(writer, lines)
        local okE, kept = pcall(storage.exists, storage, LOG_NAME)
        if okE and kept then
            print("[SFTest] log: ~/Zomboid/mod_storage/" .. MOD_ID .. "/" .. LOG_NAME)
            return
        end
        print("[SFTest] mod storage refused " .. LOG_NAME)
        writer = openTestLog(append, true)
    end
    if writer then
        writeLines(writer, lines)
        print("[SFTest] log: ~/Zomboid/Lua/" .. LOG_NAME)
    else
        print("[SFTest] no log written (" .. LOG_NAME .. ")")
    end
end
SFTest._writeTestLog = writeTestLog

-- SFTest.run's areas: each takes the run's context t (player, inventory, stats, lines, check) and adds its checks.
local function checkRegistries(t)
    local check = t.check
    -- The registries resolve the ids styles name.
    local okTag, tag = pcall(function() return ItemTag.get(ResourceLocation.of("base:crowbar")) end)
    check(okTag and tag ~= nil and tostring(tag) == "base:crowbar", "ItemTag base:crowbar resolves and prints its id")
    local okCat, category = pcall(function() return WeaponCategory.get(ResourceLocation.of("base:longblade")) end)
    check(okCat and category ~= nil and tostring(category) == "base:longblade",
        "WeaponCategory base:longblade resolves")
    local okMissing, missing = pcall(function() return ItemTag.get(ResourceLocation.of("sftest:nothing")) end)
    check(not okMissing or missing == nil, "an unknown tag gives nil or an error (both mean no match)")
end

local function checkFlashes(t)
    -- The options that turn flashes off (SF_Flash.lua), the game's and ours, and the limit.
    local check = t.check
    local core = getCore()
    check(core.getOptionDisableLightningDuringStorms ~= nil, "the game's Disable Lightning During Storms can be read")
    check(StyleFrameworkOptions.reduceFlashing ~= nil, "Options > Mods > Style Framework has Reduce flashing")
    if SF.reducedFlashing() then
        check(not SF.mayFlash(), "flashing is reduced: no flash is allowed")
    else
        SF._Flash.EVERY_MS, t.flashEvery = 60000, SF._Flash.EVERY_MS
        SF.mayFlash()
        local same = SF._Flash.SAME_MS
        SF._Flash.SAME_MS = -1
        check(not SF.mayFlash(), "a second flash straight after isn't allowed")
        SF._Flash.EVERY_MS, SF._Flash.SAME_MS = t.flashEvery, same
    end
end

local function checkPreviewScene(t)
    local check, lines = t.check, t.lines
    -- The chain editor's preview: the game's 3D scene and the editor AnimSet it loops clips in, and with the
    -- Style Framework - Preview mod, its Java reaching the scene's characters in this version of the game.
    check(UI3DScene ~= nil, "UI3DScene (the preview's 3D scene) is exposed to Lua")
    local helper = rawget(_G, "StyleFrameworkPreview")
    if helper then
        local okAvail, available = pcall(helper.isAvailable)
        check(okAvail and available == true, "Style Framework - Preview reaches the scene's characters")
    else
        lines[#lines + 1] = "skip Style Framework - Preview isn't loaded: the preview is the mannequin"
    end
end

local function checkItemMatches(t)
    local check, player = t.check, t.player
    -- Real items against compiled matches.
    local katana = instanceItem("Base.Katana")
    local crowbar = instanceItem("Base.Crowbar")
    local function fits(match, item)
        local fn = assert(Match.compile(match))
        return fn(player, { primary = item, worn = {} })
    end
    check(fits({ primary = { categories = { "base:longblade" } } }, katana), "a katana is a long blade")
    check(not fits({ primary = { categories = { "base:spear" } } }, katana), "a katana isn't a spear")
    check(fits({ primary = { tags = { "base:crowbar" } } }, crowbar), "a crowbar has the base:crowbar tag")
    check(fits({ primary = { ranged = false } }, katana), "a katana isn't ranged")
end

local function checkGrips(t)
    local check, player = t.check, t.player
    -- Grips follow the game's equip rules, on real items.
    local function grips(fullType)
        local list = SF.gripsFor(instanceItem(fullType))
        return table.concat(list, ",")
    end
    check(grips("Base.Katana") == "primary,secondary,both", "a katana: either hand or both (" ..
        grips("Base.Katana") .. ")")
    check(grips("Base.Nightstick") == "primary,secondary", "a nightstick: either hand (" ..
        grips("Base.Nightstick") .. ")")
    check(grips("Base.HandTorch") == "primary,secondary", "a flashlight: either hand")
    check(grips("Base.Tshirt_DefaultTEXTURE") == "", "a T-shirt isn't held (" ..
        grips("Base.Tshirt_DefaultTEXTURE") .. ")")
    check(grips("Base.Apple") == "", "an apple isn't held (" .. grips("Base.Apple") .. ")")
    local okCatalogue = pcall(function() return SF.catalogue(player) end)
    check(okCatalogue, "the catalogue builds from the real inventory")
end

local function checkAcceptance(t)
    local check = t.check
    -- Acceptance lists: the dev kit's added items, and the item scripts they name.
    check(SF.accepts("sf_dev_baton", "Base.Nightstick"), "acceptItems before registering reached the baton style")
    check(SF.accepts("sf_dev_blade_main", "Base.CrudeSword"), "acceptItems added the crude sword to a blade style")
    for _, key in ipairs({ "Base.Katana", "Base.Machete", "Base.CrudeSword", "Base.Sword", "Base.Sword_Scrap",
        "Base.Nightstick" }) do
        local script = getScriptManager():FindItem(key)
        check(script ~= nil, key .. " is an item" .. (script and (": " .. script:getDisplayName()) or ""))
    end
end

local function checkAttacks(t)
    local check, player, stats = t.check, t.player, t.stats
    -- Attacks: the stat calls heavy costs use, on the real character (restored after), and the dev katana.
    local endurance, fatigue = stats:get(CharacterStat.ENDURANCE), stats:get(CharacterStat.FATIGUE)
    stats:remove(CharacterStat.ENDURANCE, 0.01)
    stats:add(CharacterStat.FATIGUE, 0.01)
    local lowered = stats:get(CharacterStat.ENDURANCE) < endurance or endurance <= 0
    local raised = stats:get(CharacterStat.FATIGUE) > fatigue or fatigue >= 1
    stats:set(CharacterStat.ENDURANCE, endurance)
    stats:set(CharacterStat.FATIGUE, fatigue)
    check(lowered, "removing endurance lowers it")
    check(raised, "adding fatigue raises it")
    local katanaStyle = SF.getStyle("sf_dev_katana")
    check(katanaStyle ~= nil and katanaStyle.attacks ~= nil and katanaStyle.attacks.heavy ~= nil,
        "the dev katana style has a chain and a heavy move")
    check(type(SF.getNextMove(player)) == "string", "the next move reads (" .. tostring(SF.getNextMove(player)) .. ")")
end

local function checkLoadout(t)
    local check, player, inventory = t.check, t.player, t.inventory
    -- The real player's loadout, with a ring worn at its location.
    local ring = inventory:AddItem("Base.Ring_Right_RingFinger_Gold")
    local location = ring:getBodyLocation()
    player:setWornItem(location, ring)
    local loadout = SF.getLoadout(player)
    check(loadout.worn["base:right_ringfinger"] == ring, "a worn ring is keyed base:right_ringfinger")
    check(type(loadout.signature) == "string" and loadout.signature ~= "", "the loadout has a signature")
    player:removeWornItem(ring)
    inventory:Remove(ring)
end

local function checkVariables(t)
    local check, player = t.check, t.player
    -- Variables round-trip on the real character.
    -- The slots follow what's held: one live set (both, or primary and secondary).
    local slots = SF.getLoadout(player).slots
    check(slots.both.live ~= slots.primary.live and slots.primary.live == slots.secondary.live,
        "either both hands or the two single hands are live")

    -- Each slot's variable round-trips on the real character.
    SF.refresh(player)
    local any = false
    for _, slot in ipairs(SF.SLOTS) do
        local active = SF.getActiveStyle(player, slot)
        any = any or active ~= nil
        check(player:getVariableString(SF.VARIABLES[slot]) == (active and active.id or ""),
            SF.VARIABLES[slot] .. " matches the " .. slot .. " style")
    end
    check(player:getVariableBoolean("SFActive") == any, "SFActive matches")
end

local function checkSparkAim(t)
    local check, player, lines = t.check, t.player, t.lines
    do
        -- Its aim: straight ahead without the aim held, the cursor with it.
        local aimingWas = player:isAiming()
        local canAim = type(player.setIsAiming) == "function"
        if canAim then pcall(player.setIsAiming, player, false) end
        local ahead = SF.abilityAimPoint(player, 5)
        local dir = player:getForwardDirection()
        check(not ahead.aimed and math.abs(ahead.x - (player:getX() + dir:getX() * 5)) < 0.05
            and math.abs(ahead.y - (player:getY() + dir:getY() * 5)) < 0.05, "aim not held: 5 tiles straight ahead")
        if canAim and player:getJoypadBind() == -1 then
            pcall(player.setIsAiming, player, true)
            local aimed = SF.abilityAimPoint(player, 5)
            local okMouse, mx, my = pcall(ISCoordConversion.ToWorld, getMouseXScaled(), getMouseYScaled(),
                SF.aimHeight(player))
            pcall(player.setIsAiming, player, aimingWas)
            check(aimed.aimed and okMouse and math.abs(aimed.x - mx) < 0.05 and math.abs(aimed.y - my) < 0.05,
                "aim held: the mouse cursor (" .. string.format("%.1f, %.1f", aimed.x, aimed.y) .. ")")
        else
            lines[#lines + 1] = "skip aim held: no setIsAiming on the player, or a controller player"
        end
    end
end

local function checkSparkUse(t)
    local check, player, stats, lines = t.check, t.player, t.stats, t.lines
    do
        -- Using it: the server side runs, it spends both resources, and its cooldown holds.
        if SF.abilityCooldownLeft(player, "sf_dev_spark") > 0 then
            lines[#lines + 1] = "skip using Dev: Spark: it's recharging (run again in 2 s)"
        else
            local enduranceWas = stats:get(CharacterStat.ENDURANCE)
            stats:set(CharacterStat.ENDURANCE, 1)
            SFDevKit.charge = SFDevKit.CHARGE
            local sparks = #SFDevKit.sparks
            local okUse, why = SF.useAbilitySlot(player, 1)
            check(okUse, "slot 1 uses Dev: Spark" .. (okUse and "" or (" (" .. tostring(why) .. ")")))
            check(#SFDevKit.sparks == sparks + 1, "its server side ran")
            check(math.abs(stats:get(CharacterStat.ENDURANCE) - 0.99) < 0.005
                and SFDevKit.charge == SFDevKit.CHARGE - 1,
                "it spent 1% endurance and 1 dev charge")
            local okAgain, whyAgain = SF.useAbilitySlot(player, 1)
            check(not okAgain and whyAgain == "UI_SF_Ability_Recharging", "used again at once: recharging")
            stats:set(CharacterStat.ENDURANCE, enduranceWas)
            SFDevKit.charge = SFDevKit.CHARGE
        end
    end
end

local function checkStylesTab(t)
    local check, player = t.check, t.player
    do
        local window = getPlayerInfoPanel(0)
        check(SF.openAbilitiesTab(player) == true and window ~= nil and window.sfStylePage ~= nil,
            "the character window has a Styles tab, opened on the ability picker")
        local page = window and window.sfStylePage
        if page then
            check(page.view == "abilities", "openAbilitiesTab shows the ability picker")
            page:setView("main")
            local sections = 0
            for _ in pairs(page.mainButtons) do sections = sections + 1 end
            check(sections == 5 + SF.ABILITY_SLOTS,
                "the Styles page has a section per input (attack/aim/guard/sneak/rest + HK)")
            check(page.mainButtons.guard.ability:isEnabled() and not page.mainButtons.hk1.chain:isEnabled(),
                "the guard ability opens the block pick; HK chains are placeholders")
            local View = require "StyleFramework/SF_StyleView"
            for _, source in ipairs({ "source:some_mod:", "technique:sf_dev_spark" }) do
                local named = View.chainButtonLabel({ source = source, holdName = "Held" })
                check(type(named) == "string" and named ~= "", "the chain button names a chain from " .. source)
            end
            page:openAbilities(1)
            check(page.view == "abilities" and page.abilityPicker.slot == 1, "the HK row opens the picker on its slot")
            page:setView("main")
        end
    end
end

local function checkAbilities(t)
    local check, player = t.check, t.player
    -- Abilities, with the dev kit's Dev: Spark.
    local spark = SF.getAbility("sf_dev_spark")
    check(spark ~= nil, "the dev kit registered Dev: Spark")
    if spark and SFDevKit then
        local md = player:getModData()
        local savedSlots = {}
        for slot = 1, SF.ABILITY_SLOTS do
            savedSlots[slot] = SF.getAbilitySlotId(player, slot)
        end
        check(SF.setAbilitySlot(player, 1, "sf_dev_spark") and SF.getAbilitySlot(player, 1) == spark,
            "Dev: Spark goes in slot 1")
        check(type(SF.abilitySlotKeyName(1)) == "string", "slot 1's key reads (" .. SF.abilitySlotKeyName(1) .. ")")
        checkSparkAim(t)
        checkSparkUse(t)
        checkStylesTab(t)
        md.SFAbilities.slots = savedSlots
    end
end

local function checkDodge(t)
    local check, player, lines = t.check, t.player, t.lines
    -- Dodge: while aiming, the variables play the clip and a second dodge at once is refused.
    if SF.dodge then
        local aimingWas = player:isAiming()
        local canAim = type(player.setIsAiming) == "function"
        if canAim then pcall(player.setIsAiming, player, true) end
        if SF.dodge(player, "back") then
            check(player:getVariableBoolean("SFDodging") == true and player:getVariableString("SFDodge") == "back",
                "dodge: the variables play the back clip")
            check(SF.dodge(player, "left") == false, "dodge: not again while dodging / on cooldown")
            check(SF._Dodge.DIRS.front == true, "dodge: W's front is a leap direction (try SFDevKit.dodge(\"front\"))")
        else
            lines[#lines + 1] = "skip dodge: refused (cooldown?)"
        end
        if canAim then pcall(player.setIsAiming, player, aimingWas) end
    end
end

local function checkTechniques(t)
    local check, player = t.check, t.player
    -- Techniques: a run takes the swings (getCombo) and ends when stopped.
    if SF._Techniques and SF.getAbility("sf_dev_slash") then
        check(SF.isTechnique("sf_dev_slash"), "technique: Dev: Slash is one")
        check(SF._Techniques.start(player, "sf_dev_slash"), "technique: a run starts")
        local _, src = SF.getCombo(player)
        check(src == "technique:sf_dev_slash", "technique: the swings play its chain")
        SF._Techniques.stop(player)
        check(SF.activeTechnique(player) == nil, "technique: stopped, the normal chain is back")
    end
end

local function checkNpcTargets(t)
    local check, player, lines = t.check, t.player, t.lines
    -- NPCs nearby as effect targets: an NPC that isn't a zombie body travels by its NPC id, and is found again.
    local Effects = SF._Effects
    local npcs = 0
    if SF.forEachNpc then
        SF.forEachNpc(function(npc, kind)
            if npc:DistTo(player) <= 10 then
                npcs = npcs + 1
                local refKind, _, npcId = Effects.targetRef(npc)
                if instanceof(npc, "IsoZombie") then
                    check(refKind == "zombie", kind .. " NPC (a zombie body) travels as a zombie")
                else
                    local found = Effects.findTarget(refKind, -1, { x = npc:getX(), y = npc:getY(), z = npc:getZ() },
                        npcId)
                    check(refKind == "npc" and found == npc, kind .. " NPC travels by its NPC id (" .. tostring(npcId)
                        .. ") and is found again")
                end
            end
        end)
    end
    if npcs == 0 then
        lines[#lines + 1] = "skip NPC effect targets: no NPC within 10 tiles"
    end
end

local function checkNpcDamage(t)
    local check, player = t.check, t.player
    -- NPC Damage from Players: the sandbox option as a multiplier, for real players only.
    local percent = tonumber(SandboxVars and SandboxVars.StyleFramework
        and SandboxVars.StyleFramework.NpcDamageFromPlayers) or 100
    check(math.abs(SF.npcDamageScale(player) - percent / 100) < 1e-9 and SF.npcDamageScale(nil) == 1,
        "NPC Damage from Players is " .. percent .. "%: players' hits on NPCs x" .. SF.npcDamageScale(player))
end

local function checkCursorTargeting(t)
    local check, player, lines = t.check, t.player, t.lines
    -- Cursor targeting: the nearest zombie or NPC, with the mouse reading set to its feet and its chest.
    local nearest, nearestD = nil, 10
    local function consider(o)
        if o and o ~= player and not o:isDead() and math.floor(o:getZ()) == math.floor(player:getZ()) then
            local d = o:DistTo(player)
            if d < nearestD then nearest, nearestD = o, d end
        end
    end
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do consider(zombies:get(i)) end
    if SF.forEachNpc then SF.forEachNpc(function(npc) consider(npc) end) end
    if not nearest then
        lines[#lines + 1] = "skip cursor targeting: no zombie or NPC within 10 tiles"
    else
        local zoom = getCore():getZoom(0)
        local mx, my = getMouseXScaled, getMouseYScaled
        local function pointAt(height)
            local sx, sy = ISCoordConversion.ToScreen(nearest:getX(), nearest:getY(), nearest:getZ() + height)
            getMouseXScaled = function() return sx / zoom end
            getMouseYScaled = function() return sy / zoom end
            local found = SF.characterUnderCursor(player)
            local wx, wy = ISCoordConversion.ToWorld(sx / zoom, sy / zoom, nearest:getZ() + height)
            return found, wx, wy
        end
        local okFeet, feet, fx, fy = pcall(pointAt, 0)
        local okChest, chest, cx, cy = pcall(pointAt, 0.35)
        getMouseXScaled, getMouseYScaled = mx, my
        local what = (SF.npcKind(nearest) or "zombie") .. string.format(" at %.1f, %.1f (zoom %.2f)", nearest:getX(),
            nearest:getY(), zoom)
        check(okFeet and feet == nearest, "the cursor on the feet of the " .. what .. " finds it (reads back "
            .. string.format("%.1f, %.1f", tonumber(fx) or -1, tonumber(fy) or -1) .. ")")
        check(okChest and chest == nearest, "the cursor on the chest of the " .. what .. " finds it (reads back "
            .. string.format("%.1f, %.1f", tonumber(cx) or -1, tonumber(cy) or -1) .. ")")
    end
end

local AREAS = { checkRegistries, checkPreviewScene, checkFlashes, checkItemMatches,
    checkGrips, checkAcceptance, checkAttacks,
    checkLoadout, checkVariables, checkAbilities, checkDodge, checkTechniques, checkNpcTargets, checkNpcDamage,
    checkCursorTargeting }

function SFTest.run()
    local lines, fails, checks = {}, 0, 0
    local function check(ok, message)
        checks = checks + 1
        if not ok then
            fails = fails + 1
        end
        lines[#lines + 1] = (ok and "ok   " or "FAIL ") .. message
    end
    local player = getSpecificPlayer(0)
    local t = { player = player, inventory = player:getInventory(), stats = player:getStats(), lines = lines,
        check = check }
    for _, area in ipairs(AREAS) do area(t) end

    lines[#lines + 1] = string.format("%d checks, %d failed", checks, fails)
    for _, line in ipairs(lines) do print("[SFTest] " .. line) end
    writeTestLog(lines, false)
    return fails == 0
end

-- Shrine summon guard (run from debug console: SFTest.summonGuard()). A summon offer without a place moves no one,
-- and the server's check (SF_RelayServer.lua) refuses a request with no args or naming the sender, and never sends
-- an offer for them. Run it in single player, where the server Lua is loaded too; it moves no one.
function SFTest.summonGuard()
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local results, x, y = {}, p:getX(), p:getY()
    local function check(ok, message) results[#results + 1] = (ok and "ok   " or "FAIL ") .. message return ok end
    local all = true
    local UI = SF._ShrineUI
    all = check(UI ~= nil and UI.promptSummon ~= nil, "the shrine window's promptSummon is loaded") and all
    if UI and UI.promptSummon then
        UI.promptSummon("SFTest", p, nil, nil, nil, false)
        all = check(p:getX() == x and p:getY() == y, "an offer without coordinates moves no one") and all
    end
    all = check(type(SF._relaySummon) == "function", "the server's summon check is loaded") and all
    if SF._relaySummon then
        all = check(SF._relaySummon(p, nil) == false, "a request without args is refused") and all
        all = check(SF._relaySummon(p, { targetUsername = p:getUsername() }) == false,
            "a request naming the sender is refused") and all
    end
    for _, line in ipairs(results) do print("[SFTest] summonGuard " .. line) end
    print("[SFTest] summonGuard " .. (all and "PASS" or "FAIL"))
    return all
end

-- Fast travel API & UI smoke test (run from debug console: SFTest.fastTravel()).
function SFTest.fastTravel()
    local FT = require "StyleFramework/SF_FastTravel"
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    if not FT.getFastTravel("sf_devkit_ft") then
        FT.registerFastTravel("sf_devkit_ft", { name = "DevKit Travel", maxAnchors = 3, castSeconds = 1.0 })
    end
    local a = FT.saveTravelAnchor(p, "sf_devkit_ft", "DevKit Spot")
    local ok = a ~= nil and FT.getTravelAnchor(p, "sf_devkit_ft", a.id) ~= nil
    if a then
        FT.updateTravelAnchor(p, "sf_devkit_ft", a.id, { name = "Renamed Spot" })
        ok = ok and FT.getTravelAnchor(p, "sf_devkit_ft", a.id).name == "Renamed Spot"
        FT.removeTravelAnchor(p, "sf_devkit_ft", a.id)
    end
    local win = FT.openFastTravelUI and FT.openFastTravelUI(p, "sf_devkit_ft")
    if win then win:close() end
    print("[SFTest] fastTravel " .. (ok and "PASS" or "FAIL"))
    return ok
end

-- Generic NPC Abilities smoke test (run from debug console: SFTest.npcAbilities()).
function SFTest.npcAbilities()
    local NA = require "StyleFramework/SF_NpcAbilities"
    local p = getSpecificPlayer(0)
    if not p then print("[SFTest] no player 0") return false end
    local npc = SFDevKit and SFDevKit.nearestNpc and SFDevKit.nearestNpc(p, 20) or nil
    if not npc then
        print("[SFTest] npcAbilities SKIP (no NPC within 20 tiles; spawn one with SFDevKit.spawnNpc())")
        return true
    end
    local known = NA.getNpcAbilities(npc)
    print("[SFTest] npcAbilities npc=" .. tostring(NA.npcId(npc)) .. " kind=" .. tostring(NA.npcKind(npc))
        .. " abilities=" .. (#known > 0 and table.concat(known, ",") or "none"))
    return true
end

-- Unified NPC Faction Apply List & Sandbox Faction Picker smoke test (run from debug console: SFTest.npcFactions()).
function SFTest.npcFactions()
    local NF = require "StyleFramework/SF_NpcFactions"
    local lists = NF.getNpcApplyLists()
    local factions = NF.discoverNpcFactions()
    local win = NF.openNpcFactionsUI and NF.openNpcFactionsUI(getSpecificPlayer(0))
    if win then win:close() end
    local pickerOk = false
    if SF_SandboxFactionPicker then
        local picker = SF_SandboxFactionPicker:new(0, 0, 280, nil, { name = "SFTest.NpcApplyFactions", text = "" }, "")
        picker:initialise()
        picker:instantiate()
        if #picker.availableKeys > 0 then
            local k = picker.availableKeys[1]
            picker:addFaction(k)
            local added = picker:getText() == k
            picker:removeFaction(k)
            pickerOk = added and picker:getText() == ""
        else
            pickerOk = true
        end
    end
    print(string.format("[SFTest] npcFactions PASS lists=%d discovered=%d picker=%s", #lists, #factions,
        tostring(pickerOk)))
    return pickerOk
end
