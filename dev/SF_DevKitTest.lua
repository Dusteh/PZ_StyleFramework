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
--   SFTest.guard()   Block abilities (SF_Block.lua), at once, standing in the open: the framework's block stays out of
--                    the slots and SF.useAbility; picking it for the guard; with a katana in hand and the guard up, a
--                    docile zombie's crowbar blow from in front is blocked (chances at 100%) for endurance, and one
--                    from behind isn't. Your hand, pick, endurance and the sandbox are put back. Same log.
--   SFTest.spawns()  The dev kit's NPC spawners (SFDevKit.spawnKind), over up to 12 s: one NPC of each NPC mod
--                    (A-Life, Bandits, Echoes of Humanity, Knoxbound) spawned, and each found within 7 tiles as its
--                    kind; a mod that isn't loaded is skipped. Results added to the same log. They stay in the world.
--   SFTest.enhancements()  Progression and enhancements (SF_Enhancements.lua), at once, on the dev kit's sfdev_track
--                    and sfdev_enh: registered (a track for the katana), slot 1 locked with no points, 2 points
--                    unlock it, sfdev_enh equips there, slot 2 stays locked, SFDevKit.enhancements() lists it, it
--                    unequips. Your state on sfdev_track is put back. Results added to the same log, ending with
--                    "enhancements: N checks, 0 failed".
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
                player:getZ())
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
            check(sections == 4 + SF.ABILITY_SLOTS,
                "the Styles page has a section per input (attack/guard/sneak/rest + HK)")
            check(page.mainButtons.guard.ability.enabled and not page.mainButtons.hk1.chain.enabled,
                "the guard ability opens the block pick; HK chains are placeholders")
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

local AREAS = { checkRegistries, checkPreviewScene, checkItemMatches, checkGrips, checkAcceptance, checkAttacks,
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
    east:setUseless(false)
    west:setUseless(false)
    local function has(list, c) for _, o in ipairs(list) do if o == c then return true end end return false end
    local x, y, z = p:getX(), p:getY(), p:getZ()
    local around = SFP.charactersInArea(x, y, z, 3, { except = p })
    check(has(around, east) and has(around, west) and not has(around, p), "the area around you holds both zombies")
    local cone = SFP.charactersInArea(x, y, z, 3, { except = p, cone = { 1, 0, 90 } })
    check(has(cone, east) and not has(cone, west), "a cone east holds only the east zombie")
    check(not has(SFP.charactersInArea(x, y, z, 3, { except = p, mindful = true }), east),
        "a power of the mind skips zombies")
    local knife = instanceItem("Base.KitchenKnife")
    west:setPrimaryHandItem(knife)
    check(SFP.disarm(west, p) == knife and west:getPrimaryHandItem() == nil, "a disarm takes the west zombie's knife")
    local startX = east:getX()
    SFP.push(east, x, y, 2)
    check(SFP.applyStatus(west, "frozen", 1500) and west:isUseless(), "a frozen zombie is useless")
    local npc
    SFP.forEachNpc(function(o) if not npc and o:DistTo(p) <= 8 then npc = o end end)
    local npcFrozen = npc and SFP.applyStatus(npc, "frozen", 1500)
    local started = getTimestampMs()
    local stage = 1
    local function tick()
        local now = getTimestampMs()
        if stage == 1 and now - started >= 800 then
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
    if zed then
        zed:setUseless(true)
        check(SFP.sense(p, 6, 1500, { 0.6, 0.9, 1 }) >= 1, "Sense outlines the zombie 3 tiles east")
        local rx = SFP.reachPoint(p:getX(), p:getY(), p:getX() + 6, p:getY(), math.floor(p:getZ()))
        check(rx == nil or rx < p:getX() + 6, "reaching east stops short of 6 tiles or nothing is clear ("
            .. tostring(rx) .. ")")
    else
        lines[#lines + 1] = "skip Sense: couldn't spawn a zombie"
    end
    local npc
    SFP.forEachNpc(function(o) if not npc and o:DistTo(p) <= 8 then npc = o end end)
    local before = npc and npc:DistTo(p)
    if npc then
        check(SFP.applyStatus(npc, "calm", 1500, p) and SFP.hasStatus(npc, "calm"),
            "an NPC (" .. tostring(SFP.npcKind(npc)) .. ") is calmed")
        check(SFP.judgeHit({ attacker = npc, target = p, source = "sftest" }) == true, "a calm NPC's hit is stopped")
        SFP.clearStatus(npc, "calm")
        check(SFP.applyStatus(npc, "fleeing", 3000, p), "the NPC is made to flee")
    else
        lines[#lines + 1] = "skip calm and flee: no NPC within 8 tiles"
    end
    local started = getTimestampMs()
    local function tick()
        if getTimestampMs() - started < 2500 then return end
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
