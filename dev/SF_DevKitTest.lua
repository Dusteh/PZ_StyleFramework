-- In-game tests of Style Framework (dev only). The offline tests (tests/offline.lua) stub the game; these check
-- what only the real game can: its registries, body location ids, the loadout of a real player, and the
-- variables on a real character.
--
--   SFTest.run()     results in ~/Zomboid/Lua/StyleFrameworkTests.log and the console
local SF = require "StyleFramework/SF_Attacks"
local Match = require "StyleFramework/SF_Match"

SFTest = {}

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
    local inventory = player:getInventory()

    -- The registries resolve the ids styles name.
    local okTag, tag = pcall(function() return ItemTag.get(ResourceLocation.of("base:crowbar")) end)
    check(okTag and tag ~= nil and tostring(tag) == "base:crowbar", "ItemTag base:crowbar resolves and prints its id")
    local okCat, category = pcall(function() return WeaponCategory.get(ResourceLocation.of("base:longblade")) end)
    check(okCat and category ~= nil and tostring(category) == "base:longblade",
        "WeaponCategory base:longblade resolves")
    local okMissing, missing = pcall(function() return ItemTag.get(ResourceLocation.of("sftest:nothing")) end)
    check(not okMissing or missing == nil, "an unknown tag gives nil or an error (both mean no match)")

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
    local okCat = pcall(function() return SF.catalogue(player) end)
    check(okCat, "the catalogue builds from the real inventory")

    -- Acceptance lists: the dev kit's added items, and the item scripts they name.
    check(SF.accepts("sf_dev_baton", "Base.Nightstick"), "acceptItems before registering reached the baton style")
    check(SF.accepts("sf_dev_blade_main", "Base.CrudeSword"), "acceptItems added the crude sword to a blade style")
    for _, key in ipairs({ "Base.Katana", "Base.Machete", "Base.CrudeSword", "Base.Sword", "Base.Sword_Scrap",
        "Base.Nightstick" }) do
        local script = getScriptManager():FindItem(key)
        check(script ~= nil, key .. " is an item" .. (script and (": " .. script:getDisplayName()) or ""))
    end

    -- Attacks: the stat calls heavy costs use, on the real character (restored after), and the dev katana.
    local stats = player:getStats()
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

    -- The real player's loadout, with a ring worn at its location.
    local ring = inventory:AddItem("Base.Ring_Right_RingFinger_Gold")
    local location = ring:getBodyLocation()
    player:setWornItem(location, ring)
    local loadout = SF.getLoadout(player)
    check(loadout.worn["base:right_ringfinger"] == ring, "a worn ring is keyed base:right_ringfinger")
    check(type(loadout.signature) == "string" and loadout.signature ~= "", "the loadout has a signature")
    player:removeWornItem(ring)
    inventory:Remove(ring)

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

    lines[#lines + 1] = string.format("%d checks, %d failed", checks, fails)
    local writer = getFileWriter("StyleFrameworkTests.log", true, false)
    for _, line in ipairs(lines) do
        print("[SFTest] " .. line)
        writer:write(line .. "\n")
    end
    writer:close()
    return fails == 0
end
