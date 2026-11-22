-- In-game tests of Style Framework (dev only). The offline tests (tests/offline.lua) stub the game; these check
-- what only the real game can: its registries, body location ids, the loadout of a real player, and the
-- variables on a real character.
--
--   SFTest.run()     results in ~/Zomboid/Lua/StyleFrameworkTests.log and the console
local SF = require "StyleFramework/SF_API"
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
    SF.refresh(player)
    local active = SF.getActiveStyle(player)
    check(player:getVariableString("SFStyle") == (active and active.id or ""), "SFStyle matches the active style")
    check(player:getVariableBoolean("SFActive") == (active ~= nil), "SFActive matches")

    lines[#lines + 1] = string.format("%d checks, %d failed", checks, fails)
    local writer = getFileWriter("StyleFrameworkTests.log", true, false)
    for _, line in ipairs(lines) do
        print("[SFTest] " .. line)
        writer:write(line .. "\n")
    end
    writer:close()
    return fails == 0
end
