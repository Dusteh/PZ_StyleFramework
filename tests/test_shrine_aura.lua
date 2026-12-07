-- Characterization tests of the shrine passive aura (SH.tickAura: light, ambient sound, zombie repulsion, sleep/rest
-- healing and the non-zombie infection cure; SH.repelZombiesAround, SH.applySleepHealing) and the consume-on-read
-- registry (SF.registerConsumeOnRead, SH.checkConsumeOnRead, the ISReadABook.complete hook): every return's values
-- and arity, what is logged, and the wiring (a load of SF_Shrines.lua adds one OnTick handler and its two
-- OnGameStart hooks, and wraps ISReadABook / ISMoveableSpriteProps once). Loaded by tests/offline.lua (T: check).
-- The game globals and SF fields it patches are put back at the end, also on error.

local check, SF, SH

local GLOBALS = { "getCell", "getSpecificPlayer", "getPlayer", "IsoLightSource", "getWorld",
    "sendRemoveItemFromContainer", "ISReadABook", "ISMoveableSpriteProps" }

local function pack(...)
    return { n = select("#", ...), ... }
end

local logged
local function lastLog()
    return logged[#logged] or {}
end

-- A Java-style list over t (size: t.n or #t, 0-based get).
local function jlist(t)
    return { size = function() return t.n or #t end, get = function(_, i) return t[i + 1] end }
end

local function shrineObj(sprite)
    return { getSprite = function() return { getName = function() return sprite end } end }
end

-- A cell whose only square is (sx, sy, sz), holding objs; lamps added/removed are kept, zombies are its list.
local function makeCell(sx, sy, sz, objs, zombies)
    local cell = { added = {}, removed = {} }
    local sq = { getX = function() return sx end, getY = function() return sy end, getZ = function() return sz end,
        getObjects = function() return jlist(objs) end }
    function cell.getGridSquare(_, x, y, z)
        if x == sx and y == sy and z == sz then return sq end
        return nil
    end
    function cell.addLamppost(_, l) cell.added[#cell.added + 1] = l end
    function cell.removeLamppost(_, l) cell.removed[#cell.removed + 1] = l end
    function cell.getZombieList() return jlist(zombies or {}) end
    return cell
end

local function bodyPart(scratch, cut, deep, infected)
    local bp = { health = 0, scratch = scratch or 0, cut = cut or 0, deep = deep or 0, infected = infected,
        sets = 0 }
    function bp.AddHealth(_, v) bp.health = bp.health + v end
    function bp.getScratchTime() return bp.scratch end
    function bp.setScratchTime(_, v) bp.scratch, bp.sets = v, bp.sets + 1 end
    function bp.getCutTime() return bp.cut end
    function bp.setCutTime(_, v) bp.cut, bp.sets = v, bp.sets + 1 end
    function bp.getDeepWoundTime() return bp.deep end
    function bp.setDeepWoundTime(_, v) bp.deep, bp.sets = v, bp.sets + 1 end
    function bp.isInfectedWound() return bp.infected end
    function bp.setInfectedWound(_, v) bp.infected = v end
    function bp.setWoundInfectionLevel(_, v) bp.infLevel = v end
    return bp
end

-- A player at (x, y, z); asleep unless awake; parts are its body parts.
local function player(x, y, z, parts, awake)
    local p = { dead = false }
    function p.getX() return x + 0.5 end
    function p.getY() return y + 0.5 end
    function p.getZ() return z end
    function p.isDead() return p.dead end
    function p.isAsleep() return not awake end
    function p.getBodyDamage() return { getBodyParts = function() return jlist(parts or {}) end } end
    return p
end

local function zombie(x, y, z, how)
    local zb = { at = {} }
    function zb.getX() return x end
    function zb.getY() return y end
    function zb.getZ() return z end
    if how ~= "bare" then zb.isDead = function() return how == "dead" end end
    if how == "set" then
        zb.setX = function(_, v) zb.at.X = v end
        zb.setY = function(_, v) zb.at.Y = v end
    elseif how ~= "bare" then
        zb.pathToLocationF = function(_, tx, ty, tz) zb.at = { X = tx, Y = ty, Z = tz } end
    end
    zb.npc = how == "npc"
    return zb
end

local function sleepHealing()
    local r = pack(SH.applySleepHealing(nil, {}))
    check(r.n == 0, "aura sleep: no player returns nothing")
    r = pack(SH.applySleepHealing({}, {}))
    check(r.n == 0, "aura sleep: a player without body damage returns nothing")
    local bp = bodyPart(2, 0.1, 1, true)
    r = pack(SH.applySleepHealing(player(0, 0, 0, { bp }, true), {}))
    check(r.n == 0 and bp.health == 0 and bp.scratch == 2, "aura sleep: an awake player is not healed")
    local sitter = player(0, 0, 0, { bp }, true)
    sitter.isSitOnGround = function() return true end
    r = pack(SH.applySleepHealing(sitter, {}))
    check(r.n == 0 and bp.health == 0.375 and bp.scratch == 2 - 1.5 * 0.2 and bp.cut == 0
        and bp.deep == 1 - 1.5 * 0.15, "aura sleep: sitting heals at the default 1.5 rate")
    check(bp.infected == true and bp.infLevel == nil, "aura sleep: infection kept unless clearNonZombieInfection")
    local idle = bodyPart(0, 0, 0)
    SH.applySleepHealing(player(0, 0, 0, { nil, idle, n = 2 }), { sleepHealBonus = "3" })
    check(idle.health == 0.75 and idle.sets == 0, "aura sleep: string rate; zero wound times are not set")
    local inf = bodyPart(1, 0, 0, true)
    SH.applySleepHealing(player(0, 0, 0, { inf }), { sleepHealBonus = 0, clearNonZombieInfection = true })
    check(inf.infected == false and inf.infLevel == 0 and inf.health == 0 and inf.scratch == 1,
        "aura sleep: rate 0 cures infection without healing")
    local fnb = bodyPart(1, 0, 0, true)
    SH.applySleepHealing(player(0, 0, 0, { fnb }), { sleepHealBonus = function() error("x") end,
        clearNonZombieInfection = function() return true end })
    check(fnb.infected == false and fnb.health == 0.375, "aura sleep: function values; a failing rate is 1.5")
    local bare = { getScratchTime = function() return 1 end, setScratchTime = function(self, v) self.s = v end,
        isInfectedWound = function() return true end }
    r = pack(SH.applySleepHealing(player(0, 0, 0, { bare }), { clearNonZombieInfection = true }))
    check(r.n == 0 and bare.s == 1 - 1.5 * 0.2, "aura sleep: a part missing setters/AddHealth is still handled")
    local noParts = player(0, 0, 0)
    noParts.getBodyDamage = function() return {} end
    check(pack(SH.applySleepHealing(noParts, {})).n == 0, "aura sleep: body damage without parts returns nothing")
end

local function repel()
    for _, rad in ipairs({ false, 0, -1 }) do
        local r = pack(SH.repelZombiesAround(10, 10, 0, rad or nil))
        check(r.n == 1 and r[1] == 0, "aura repel: radius " .. tostring(rad) .. " -> 0")
    end
    _G.getCell = nil
    check(pack(SH.repelZombiesAround(10, 10, 0, 3)).n == 1, "aura repel: no getCell -> one value")
    check(SH.repelZombiesAround(10, 10, 0, 3) == 0, "aura repel: no getCell -> 0")
    _G.getCell = function() return {} end
    check(SH.repelZombiesAround(10, 10, 0, 3) == 0, "aura repel: a cell without a zombie list -> 0")
    local zs = { a = zombie(12.5, 10.5, 0), dead = zombie(11, 10.5, 0, "dead"), up = zombie(11, 10.5, 1.7),
        npc = zombie(11, 10.5, 0, "npc"), edge = zombie(13.5, 10.5, 0), set = zombie(10.5, 12.5, 0, "set"),
        mid = zombie(10.5, 10.5, 0), bare = zombie(11, 11, 0, "bare") }
    local list = { zs.a, zs.dead, zs.up, zs.npc, zs.edge, zs.set, zs.mid, zs.bare }
    _G.getCell = function() return makeCell(0, 0, 0, {}, list) end
    SF.isNpc = function(c) return c.npc == true end
    local r = pack(SH.repelZombiesAround(10, 10, 0, 3))
    check(r.n == 1 and r[1] == 4, "aura repel: counts the living, same-floor, non-NPC zombies inside the radius")
    check(zs.a.at.X == 15 and zs.a.at.Y == 10.5 and zs.a.at.Z == 0, "aura repel: paths a zombie to radius + 1.5")
    check(zs.mid.at.X == 15 and zs.mid.at.Y == 10.5, "aura repel: a zombie on the centre is pushed along +x")
    check(zs.set.at.X == 10.5 and zs.set.at.Y == 12.5 + 0.6, "aura repel: no pathing -> nudged 0.6 by setX/setY")
    check(zs.dead.at.X == nil and zs.npc.at.X == nil and zs.edge.at.X == nil and zs.up.at.X == nil,
        "aura repel: dead, NPC, other-floor and edge zombies are left alone")
    SF.isNpc = nil
    check(SH.repelZombiesAround(10, 10, 0, 3) == 5, "aura repel: without SF.isNpc the NPC zombie is pushed too")
end

local function setupTick(aura, objs, zombies)
    SH.reset()
    SF.registerShrine("sfa_shrine", { spritePrefix = "sfa_shrine_", aura = aura })
    local bp = bodyPart(0, 0, 0)
    local p = player(100, 100, 0, { bp })
    local cell = makeCell(103, 100, 0, objs or { shrineObj("sfa_shrine_0") }, zombies)
    _G.getSpecificPlayer = function() return p end
    _G.getCell = function() return cell end
    return p, cell, bp
end

local function tickBasics()
    SH.reset()
    local asked = false
    _G.getCell = function() asked = true end
    check(pack(SH.tickAura(5000)).n == 0 and not asked, "aura tick: no shrines registered returns before the cell")
    local p, cell, bp = setupTick({ sleepRadius = 6 })
    check(pack(SH.tickAura(999)).n == 0 and bp.health == 0, "aura tick: under 1000 ms since the last tick: nothing")
    check(pack(SH.tickAura(1000)).n == 0 and bp.health == 0.375, "aura tick: heals the sleeper inside sleepRadius")
    SH.tickAura(1999)
    check(bp.health == 0.375, "aura tick: throttled to once per 1000 ms")
    p.dead = true
    SH.tickAura(3000)
    p.dead = false
    SH.tickAura(3500)
    check(bp.health == 0.375, "aura tick: a dead player's tick still starts the 1000 ms wait")
    _G.getSpecificPlayer, _G.getPlayer = nil, function() return p end
    SH.tickAura(4000)
    check(bp.health == 0.75, "aura tick: getPlayer is used without getSpecificPlayer")
    _G.getCell = nil
    check(pack(SH.tickAura(5000)).n == 0 and bp.health == 0.75, "aura tick: no cell returns nothing")
    _G.getCell = function() return cell end
    _G.getPlayer = nil
    check(pack(SH.tickAura(6000)).n == 0, "aura tick: no player returns nothing")
end

local function tickSleepAndRepel()
    local _, _, bp = setupTick({ sleepRadius = 2 })
    SH.tickAura(1000)
    check(bp.health == 0, "aura tick: no healing outside sleepRadius")
    local objs = { shrineObj("sfa_shrine_0"), shrineObj("sfa_shrine_1"), shrineObj("other_0") }
    _, _, bp = setupTick({ sleepRadius = function() return 3 end }, objs)
    SH.tickAura(1000)
    check(bp.health == 0.375, "aura tick: one shrine square is applied once, whatever its object count")
    local z = zombie(104.5, 100.5, 0)
    setupTick({ repelZombiesRadius = 2, sleepRadius = 0 }, nil, { z })
    SH.tickAura(1000)
    check(z.at.X == 103.5 + 3.5 and z.at.Y == 100.5, "aura tick: repelZombiesRadius repels zombies")
    z = zombie(104.5, 100.5, 0)
    _, _, bp = setupTick({ sleepRadius = 0 }, nil, { z })
    SH.tickAura(1000)
    check(z.at.X == nil, "aura tick: no repelZombiesRadius -> no repel")
    SH.reset()
    SF.registerShrine("sfa_plain", { spritePrefix = "sfa_shrine_" })
    SH.tickAura(1000)
    check(bp.health == 0 and z.at.X == nil, "aura tick: a shrine without an aura does nothing")
end

local function tickLight()
    local lights = {}
    _G.IsoLightSource = { new = function(...) lights[#lights + 1] = pack(...); return lights[#lights] end }
    local p, cell = setupTick({ light = { r = 1 }, sleepRadius = 0 })
    SH.tickAura(1000)
    local l = lights[1] or {}
    check(#cell.added == 1 and cell.added[1] == l and l.n == 7 and l[1] == 103 and l[2] == 100 and l[3] == 0
        and l[4] == 1 and l[5] == 0.75 and l[6] == 0.9 and l[7] == 5, "aura tick: adds the light with its defaults")
    SH.tickAura(2000)
    check(#cell.added == 1, "aura tick: one light per shrine square")
    SH.notifyPickup(p, 103.4, 100.2, 0, "sfa_shrine_0")
    check(cell.removed[1] == l, "aura tick: picking the shrine up removes its light")
    SH.tickAura(3000)
    check(#cell.added == 2, "aura tick: the light comes back after a pickup")
    SH.reset()
    SF.registerShrine("sfa_shrine", { spritePrefix = "sfa_shrine_", aura = { light = {}, sleepRadius = 0 } })
    SH.tickAura(1000)
    check(#cell.added == 3, "aura tick: reset forgets the lights")
    _G.IsoLightSource = nil
    setupTick({ light = {}, sleepRadius = 0 })
    SH.tickAura(1000)
    check(#lights == 3, "aura tick: no IsoLightSource -> no light")
end

local function emitterWorld()
    local em = { plays = {}, vols = {}, stops = {}, playing = true }
    function em.playSound(_, name) em.plays[#em.plays + 1] = name; return 7 end
    function em.setVolume(_, id, v) em.vols[#em.vols + 1] = { id, v } end
    function em.isPlaying(_, id) return em.playing and id == 7 end
    function em.stopSound(_, id) em.stops[#em.stops + 1] = id end
    _G.getWorld = function()
        return { getFreeEmitter = function(_, x, y, z) em.at = { x, y, z }; return em end }
    end
    return em
end

local function tickSound()
    local em = emitterWorld()
    setupTick({ sound = "Hum", sleepRadius = 0 })
    SH.tickAura(1000)
    check(em.plays[1] == "Hum" and em.at[1] == 103.5 and em.at[2] == 100.5 and em.at[3] == 0,
        "aura tick: plays the sound at the shrine square")
    check(em.vols[1] and em.vols[1][1] == 7 and em.vols[1][2] == 0.25, "aura tick: default sound volume 0.25")
    SH.tickAura(2000)
    check(#em.plays == 1, "aura tick: a playing sound is not restarted")
    em.playing = false
    SH.tickAura(3000)
    check(#em.plays == 2, "aura tick: a finished sound is restarted")
    setupTick({ sound = "Hum", soundRadius = function() return 2 end, soundVolume = 0.6, sleepRadius = 0 })
    SH.tickAura(1000)
    check(em.stops[1] == 7 and #em.plays == 2, "aura tick: outside soundRadius the sound is stopped")
    setupTick({ sound = "Hum", soundRadius = 3, soundVolume = 0.6, sleepRadius = 0 })
    SH.tickAura(1000)
    check(#em.plays == 3 and em.vols[3][2] == 0.6, "aura tick: soundRadius is inclusive; soundVolume is used")
end

local function consumeRegister()
    local ok, err = pcall(function() SF.registerConsumeOnRead(5) end)
    check(not ok and tostring(err):match("test_shrine_aura%.lua:%d+: StyleFramework%.registerConsumeOnRead: "
        .. "expected function or fullType prefix string$") ~= nil, "consume: a bad matcher errors at the caller")
    local r = pack(SF.registerConsumeOnRead("Mod.Holo", "Burned out"))
    check(r.n == 1 and r[1] == true, "consume: registerConsumeOnRead returns true")
end

local function reader(noInv)
    local rd = { said = {} }
    function rd.Say(_, m) rd.said[#rd.said + 1] = m end
    rd.inv = { gone = {} }
    function rd.inv.Remove(_, it) rd.inv.gone[#rd.inv.gone + 1] = it end
    if not noInv then rd.getInventory = function() return rd.inv end end
    return rd
end

local function item(ft, cont)
    local it = {}
    if ft then it.getFullType = function() return ft end end
    if cont then it.getContainer = function() return cont end end
    return it
end

local function consumeMatching()
    SH.reset()
    local sent, called = {}, {}
    _G.sendRemoveItemFromContainer = function(c, it) sent[#sent + 1] = { c, it } end
    SF.registerConsumeOnRead("Mod.Holo", "Burned out", function(c, it) called[#called + 1] = { c, it } end)
    SF.registerConsumeOnRead(function(it) return it.yes end, nil, function() error("boom") end)
    SF.registerConsumeOnRead(function(it) if it.bad then error("bad") end return 1 end, "never")
    local rd = reader()
    for _, a in ipairs({ { nil, item("Mod.HoloX") }, { rd, nil } }) do
        local r = pack(SH.checkConsumeOnRead(a[1], a[2]))
        check(r.n == 1 and r[1] == false, "consume: a missing character or item -> false")
    end
    local r = pack(SH.checkConsumeOnRead(rd, item("Base.Book")))
    check(r.n == 1 and r[1] == false and #rd.inv.gone == 0, "consume: no rule matches -> false, nothing removed")
    check(SH.checkConsumeOnRead(rd, item("X.Mod.Holo")) == false, "consume: a string rule is a prefix only")
    check(SH.checkConsumeOnRead(rd, { bad = true }) == false, "consume: a failing or non-true matcher -> no match")
    local cont = { gone = {} }
    function cont.Remove(_, it) cont.gone[#cont.gone + 1] = it end
    local holo = item("Mod.HoloPush", cont)
    logged = {}
    r = pack(SH.checkConsumeOnRead(rd, holo))
    check(r.n == 1 and r[1] == true and cont.gone[1] == holo and #rd.inv.gone == 0, "consume: a prefix match is "
        .. "removed from its container")
    check(sent[1] and sent[1][1] == cont and sent[1][2] == holo and rd.said[1] == "Burned out",
        "consume: the removal is sent and the message said")
    check(called[1] and called[1][1] == rd and called[1][2] == holo, "consume: onConsumed gets (character, item)")
    check(lastLog().event == "item_consumed_on_read" and lastLog().fields.item == "Mod.HoloPush" and #logged == 1,
        "consume: logged item_consumed_on_read")
    return rd
end

local function consumeFallbacks(rd)
    _G.sendRemoveItemFromContainer = nil
    local tome = { yes = true }
    logged = {}
    local r = pack(SH.checkConsumeOnRead(rd, tome))
    check(r.n == 1 and r[1] == true and rd.inv.gone[1] == tome and #rd.said == 1,
        "consume: a function match without a container uses the inventory; no message -> no Say")
    check(logged[1] and logged[1].event == "consume_on_read_callback_failed" and logged[1].fields.item == ""
        and tostring(logged[1].fields.error):find("boom", 1, true) ~= nil and lastLog().fields.item == "",
        "consume: a failing onConsumed is logged and the consume still counts")
    local mute = reader(true)
    mute.Say = nil
    check(SH.checkConsumeOnRead(mute, item("Mod.Holo1")) == true and #mute.inv.gone == 0,
        "consume: nowhere to remove from and no Say still -> true")
    SH.reset()
    SF.registerConsumeOnRead("", "any")
    check(SH.checkConsumeOnRead(rd, {}) == true and rd.said[2] == "any", "consume: an empty prefix matches all")
    SH.reset()
end

-- A fresh load of SF_Shrines.lua: the handlers it registers and the PZ classes it wraps (once).
local function freshLoad(shared)
    local savedSF = {}
    for k, v in pairs(SF) do savedSF[k] = v end
    local nTick, nStart = #Events.OnTick.fns, #Events.OnGameStart.fns
    local function origRead(self) return "read", self end
    local function origPick() return "picked" end
    _G.ISReadABook = { complete = origRead }
    _G.ISMoveableSpriteProps = { pickUpMoveableInternal = origPick }
    local ok, err = pcall(function()
        dofile(shared .. "StyleFramework/SF_Shrines.lua")
        check(#Events.OnTick.fns == nTick + 1 and #Events.OnGameStart.fns == nStart + 2,
            "wiring: one OnTick handler and two OnGameStart hooks")
        local wrapped, wrappedPick = ISReadABook.complete, ISMoveableSpriteProps.pickUpMoveableInternal
        check(wrapped ~= origRead and wrappedPick ~= origPick and ISReadABook._sfConsumeHooked == true,
            "wiring: ISReadABook.complete and pickUpMoveableInternal are wrapped at load")
        for i = nStart + 1, #Events.OnGameStart.fns do Events.OnGameStart.fns[i]() end
        check(ISReadABook.complete == wrapped and ISMoveableSpriteProps.pickUpMoveableInternal == wrappedPick,
            "wiring: OnGameStart does not wrap them again")
        SF.registerConsumeOnRead("Mod.Holo", "gone")
        local rd = reader()
        local r = pack(ISReadABook.complete({ character = rd, item = item("Mod.Holo2") }, 1))
        check(r.n == 1 and r[1] == "read" and rd.said[1] == "gone", "wiring: the read hook returns one value, consumes")
        Events.OnTick.fns[#Events.OnTick.fns]()
    end)
    check(ok, "wiring: fresh load ran without error: " .. tostring(err))
    for i = #Events.OnTick.fns, nTick + 1, -1 do table.remove(Events.OnTick.fns, i) end
    for i = #Events.OnGameStart.fns, nStart + 1, -1 do table.remove(Events.OnGameStart.fns, i) end
    for k in pairs(SF) do SF[k] = nil end
    for k, v in pairs(savedSF) do SF[k] = v end
end

-- SF_ShrineAura.lua loaded on its own (the game auto-loads it before SF_Shrines.lua) defines and registers nothing.
local function standalone(shared)
    local nTick, nStart = #Events.OnTick.fns, #Events.OnGameStart.fns
    local before = {}
    for k in pairs(_G) do before[k] = true end
    local chunk = loadfile(shared .. "StyleFramework/SF_ShrineAura.lua")
    local mod = chunk and chunk()
    local added = {}
    for k in pairs(_G) do
        if not before[k] then added[#added + 1] = tostring(k) end
    end
    check(type(mod) == "table" and type(mod.setup) == "function", "aura module: returns { setup }")
    check(#added == 0, "aura module: loading it alone adds no globals: " .. table.concat(added, ","))
    check(#Events.OnTick.fns == nTick and #Events.OnGameStart.fns == nStart,
        "aura module: loading it alone registers no events")
end

local function run(shared)
    standalone(shared)
    local saved = {}
    for _, k in ipairs(GLOBALS) do saved[k] = rawget(_G, k) end
    local savedIsNpc = SF.isNpc
    local ab = SF._Abilities
    local savedLog = ab and ab.log
    if ab then ab.log = function(event, fields) logged[#logged + 1] = { event = event, fields = fields } end end
    logged = {}
    local ok, err = pcall(function()
        sleepHealing()
        repel()
        tickBasics()
        tickSleepAndRepel()
        tickLight()
        tickSound()
        consumeRegister()
        consumeFallbacks(consumeMatching())
    end)
    SH.reset()
    for _, k in ipairs(GLOBALS) do rawset(_G, k, saved[k]) end
    SF.isNpc = savedIsNpc
    freshLoad(shared)
    for _, k in ipairs(GLOBALS) do rawset(_G, k, saved[k]) end
    if ab then ab.log = savedLog end
    check(ab ~= nil, "aura: SF._Abilities is loaded so logging can be checked")
    check(ok, "aura: tests ran without error: " .. tostring(err))
end

return function(T)
    check = T.check
    SF = require "StyleFramework/SF_Shrines"
    SH = SF._Shrines
    run(T.shared)
end
