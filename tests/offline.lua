-- Offline tests of Style Framework's core: loads the mod's shared Lua with the game stubbed, and checks matching,
-- validation, selection, player choices, the animation variables and callbacks. The Photon Sword patch's style
-- is loaded too, and checked on the framework the same way.
--
--   lua5.1 tests/offline.lua
local here = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local shared = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/shared/"
package.path = shared .. "?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, msg)
    checks = checks + 1
    if not ok then
        fails = fails + 1
        -- io.write, not print: print is replaced (tests/stubs.lua) to capture what the framework prints.
        io.write("FAIL: " .. msg .. "\n")
    end
end

-- Game stubs (tests/stubs.lua): the print capture and game globals, before the framework is required -----------

local stubs = dofile(here .. "/tests/stubs.lua")
local printed, realPrint = stubs.printed, stubs.realPrint
local Item, Player, fire = stubs.Item, stubs.Player, stubs.fire

local SF = require "StyleFramework/SF_API"
require "StyleFramework/SF_Attacks"
local Match = require "StyleFramework/SF_Match"

local katana = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
local spear = Item("Base.Spear", { weapon = true, categories = { "base:spear" } })
local pistol = Item("Base.Pistol", { weapon = true, ranged = true })
local crowbar = Item("Base.Crowbar", { weapon = true, tags = { "base:crowbar" } })
local wand = Item("MyMod.Wand", { tags = { "mymod:focus" } })
local ring = Item("Base.Ring_Right_RingFinger_Gold")

-- Modular tests: every tests/test_*.lua returns function(T) and is run here with the shared helpers -------------
do
    local T = { check = check, Player = Player, Item = Item, SF = SF, Match = Match, printed = printed,
        realPrint = realPrint, here = here, shared = shared, fire = fire, crowbar = crowbar,
        katana = katana, spear = spear, pistol = pistol, wand = wand, ring = ring, now = stubs.now,
        advanceClock = stubs.advanceClock }
    -- Starts a fresh capture of what the framework prints (as `printed = {}` inline), returning it.
    T.clearPrinted = function()
        printed = stubs.clearPrinted()
        T.printed = printed
        return printed
    end
    local testsDir = here .. "/tests"
    local files = {}
    local listing = io.popen('ls "' .. testsDir .. '" 2>/dev/null')
    if listing then
        for name in listing:lines() do
            if name:match("^test_.+%.lua$") then files[#files + 1] = name end
        end
        listing:close()
    end
    table.sort(files)
    check(#files > 0, "modular tests: found tests/test_*.lua in " .. testsDir)
    for _, name in ipairs(files) do
        local chunk, loadErr = loadfile(testsDir .. "/" .. name)
        local ok, runner = chunk ~= nil, loadErr
        if chunk then ok, runner = pcall(chunk) end
        check(ok and type(runner) == "function", "modular tests: " .. name .. " loads and returns a function: "
            .. tostring(runner))
        if ok and type(runner) == "function" then
            local ran, runErr = pcall(runner, T)
            check(ran, "modular tests: " .. name .. " runs without error: " .. tostring(runErr))
        end
    end
end

print = realPrint
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
