-- Flashes kept safe (SF_Flash.lua): how often, together, turned off, and not in saturated red. Loaded by
-- tests/offline.lua, which passes a shared table of helpers. Every global it changes is put back.
return function(T)
    local check, SF = T.check, T.SF
    local Flash = require "StyleFramework/SF_Flash"
    local core, options = getCore, StyleFrameworkOptions
    local calm, own = false, false
    getCore = function() return { getOptionDisableLightningDuringStorms = function() return calm end } end
    StyleFrameworkOptions = { reduceFlashing = { getValue = function() return own end } }

    T.advanceClock(2000)
    check(SF.mayFlash() and SF.mayFlash(), "flash: those of one moment are one flash")
    T.advanceClock(Flash.SAME_MS + 10)
    check(not SF.mayFlash(), "flash: another just after waits")
    local times, worst = {}, 0
    for ms = 1, 10000, 10 do
        T.advanceClock(10)
        if SF.mayFlash() and (#times == 0 or ms - times[#times] > Flash.SAME_MS) then times[#times + 1] = ms end
    end
    for i, from in ipairs(times) do
        local n = 0
        for k = i, #times do if times[k] - from <= 1000 then n = n + 1 end end
        worst = math.max(worst, n)
    end
    check(#times >= 18 and worst <= 3, "flash: asked for all the time, never more than 3 in a second (" .. worst .. ")")
    T.advanceClock(2000)
    own = true
    check(SF.reducedFlashing() and not SF.mayFlash(), "flash: none with Reduce flashing on")
    own, calm = false, true
    check(SF.reducedFlashing() and not SF.mayFlash(), "flash: none with the game's storm lightning off")
    calm = false
    check(not SF.reducedFlashing() and SF.mayFlash(), "flash: and back")
    getCore = function() return {} end
    check(not SF.reducedFlashing(), "flash: a game without that option is fine")

    local blue, red = { 0.4, 0.7, 1 }, SF.softRed({ 1, 0.1, 0.1 })
    check(SF.softRed(blue) == blue, "flash: a colour that isn't red stays")
    check(Flash.redShare({ 1, 0.1, 0.1 }) > 0.8 and Flash.redShare(red) < 0.8 and red[1] == 1 and red[2] < 0.7,
        "flash: a saturated red is paled only as far as it must be")
    getCore, StyleFrameworkOptions = core, options
end
