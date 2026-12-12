-- In-game tests of Style Framework's shrines and fast travel (dev only); they extend SFTest (dev/SF_DevKitTest.lua,
-- loaded first). Run from the debug console:
--
--   SFTest.summonGuard()  Shrine summon guard, single player: an offer without a place moves no one, and the
--                         server's summon check refuses a request with no args or naming the sender.
--   SFTest.fastTravel()   Fast travel API and window: an anchor saved, renamed and removed; the window opens.
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Shrines"
local SFTest = SFTest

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
