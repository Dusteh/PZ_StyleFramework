-- Shrine passive auras (light, ambient hum, zombie repulsion, sleep/rest wound healing & non-zombie infection cure)
-- and the consume-on-read registry (single-use Holos / Tomes destroyed after ISReadABook), split out of
-- SF_Shrines.lua. SF_Shrines.lua requires this file and calls setup(SF, deps) where these sections used to be:
-- that is when SH.tickAura, SF.registerConsumeOnRead and SH.checkConsumeOnRead are defined and the OnTick handler
-- and the ISReadABook hook are registered. Loading this file on its own defines nothing and registers nothing.
local Aura = {}

local AURA_INTERVAL_MS = 1000
local SCAN_RADIUS = 14

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.clock() or 0) * 1000)
end

-- Passive Aura Tick (Light, Zombie Repulsion, Sleep/Rest Healing & Non-Zombie Infection Cure) --------------------

local function ensureLight(ctx, x, y, z, lightCfg)
    if not lightCfg then return end
    local activeLights = ctx.lights()
    local key = x .. "," .. y .. "," .. z
    if activeLights[key] then return end
    local cell = getCell and getCell()
    if not (cell and cell.addLamppost and IsoLightSource and IsoLightSource.new) then return end
    local ok, ls = pcall(function()
        return IsoLightSource.new(x, y, z, lightCfg.r or 0.5, lightCfg.g or 0.75, lightCfg.b or 0.9,
            lightCfg.radius or 5)
    end)
    if ok and ls then
        cell:addLamppost(ls)
        activeLights[key] = ls
    end
end

-- A living zombie on floor sz that is not a human NPC disguised as a zombie (Bandits/A-Life).
local function repellable(SF, z, sz)
    if not z or (z.isDead and z:isDead()) then return false end
    if math.floor(z:getZ()) ~= sz then return false end
    return not (SF.isNpc and SF.isNpc(z))
end

-- Sends z out to radius + 1.5 from the shrine square's centre if it is inside radius; true when it was.
local function pushZombie(z, sx, sy, sz, radius)
    local cx, cy = sx + 0.5, sy + 0.5
    local dx = z:getX() - cx
    local dy = z:getY() - cy
    local d2 = dx * dx + dy * dy
    if d2 < radius * radius then
        local len = math.sqrt(d2)
        if len < 0.05 then dx, dy, len = 1, 0, 1 end
        local ux, uy = dx / len, dy / len
        if z.pathToLocationF then
            z:pathToLocationF(cx + ux * (radius + 1.5), cy + uy * (radius + 1.5), sz)
        elseif z.setX then
            z:setX(z:getX() + ux * 0.6)
            z:setY(z:getY() + uy * 0.6)
        end
        return true
    end
    return false
end

local function repelZombiesAround(SF, sx, sy, sz, radius)
    if not radius or radius <= 0 then return 0 end
    local cell = getCell and getCell()
    local zlist = cell and cell.getZombieList and cell:getZombieList()
    if not zlist then return 0 end
    local pushed = 0
    for i = 0, zlist:size() - 1 do
        local z = zlist:get(i)
        if repellable(SF, z, sz) and pushZombie(z, sx, sy, sz, radius) then
            pushed = pushed + 1
        end
    end
    return pushed
end

-- The body damage of a sleeping or sitting player, or nil.
local function restingBodyDamage(player)
    if not player or not player.getBodyDamage then return nil end
    local asleep = (player.isAsleep and player:isAsleep()) or (player.isSitOnGround and player:isSitOnGround())
    if not asleep then return nil end
    local bd = player:getBodyDamage()
    if not bd or not bd.getBodyParts then return nil end
    return bd
end

local function cureInfection(bp)
    if bp.isInfectedWound and bp:isInfectedWound() then
        if bp.setInfectedWound then bp:setInfectedWound(false) end
        if bp.setWoundInfectionLevel then bp:setWoundInfectionLevel(0) end
    end
end

local function healPart(bp, healRate)
    if bp.AddHealth then bp:AddHealth(healRate * 0.25) end
    if bp.getScratchTime and bp:getScratchTime() > 0 then
        bp:setScratchTime(math.max(0, bp:getScratchTime() - healRate * 0.2))
    end
    if bp.getCutTime and bp:getCutTime() > 0 then
        bp:setCutTime(math.max(0, bp:getCutTime() - healRate * 0.2))
    end
    if bp.getDeepWoundTime and bp:getDeepWoundTime() > 0 then
        bp:setDeepWoundTime(math.max(0, bp:getDeepWoundTime() - healRate * 0.15))
    end
end

local function applySleepHealing(ctx, player, aura)
    local bd = restingBodyDamage(player)
    if not bd then return end
    local healRate = ctx.resolveNum(aura.sleepHealBonus, 1.5)
    local clearInf = ctx.resolveBool(aura.clearNonZombieInfection, false)
    local parts = bd:getBodyParts()
    for i = 0, parts:size() - 1 do
        local bp = parts:get(i)
        if bp then
            if clearInf then cureInfection(bp) end
            if healRate > 0 then healPart(bp, healRate) end
        end
    end
end

local function tickSound(ctx, def, sx, sy, sz, dist2)
    local soundR = ctx.resolveNum(def.aura.soundRadius, 10)
    if dist2 <= (soundR * soundR) then
        ctx.ensureSound(sx, sy, sz, def.aura.sound, def.aura.soundVolume or 0.25)
    else
        ctx.stopSoundAt(sx .. "," .. sy .. "," .. sz)
    end
end

-- One shrine square's aura; dist2 is its squared distance in squares from the player.
local function applyAura(scan, def, sx, sy, sz, dist2)
    local ctx = scan.ctx
    if def.aura.light then
        ensureLight(ctx, sx, sy, sz, def.aura.light)
    end
    if def.aura.sound then
        tickSound(ctx, def, sx, sy, sz, dist2)
    end
    local repelR = ctx.resolveNum(def.aura.repelZombiesRadius, 0)
    if repelR > 0 then
        repelZombiesAround(ctx.SF, sx, sy, sz, repelR)
    end
    local sleepR = ctx.resolveNum(def.aura.sleepRadius, 6)
    if dist2 <= (sleepR * sleepR) then
        applySleepHealing(ctx, scan.player, def.aura)
    end
end

local function tickObject(scan, sq, obj, dist2)
    local def = scan.ctx.SF.getShrineForObject(obj)
    if not (def and def.aura) then return end
    local sx, sy, sz = sq:getX(), sq:getY(), sq:getZ()
    local key = def.id .. ":" .. sx .. "," .. sy .. "," .. sz
    if scan.handled[key] then return end
    scan.handled[key] = true
    applyAura(scan, def, sx, sy, sz, dist2)
end

local function scanSquare(scan, dx, dy)
    local sq = scan.cell:getGridSquare(scan.px + dx, scan.py + dy, scan.pz)
    if not (sq and sq.getObjects) then return end
    local objs = sq:getObjects()
    for i = 0, objs:size() - 1 do
        tickObject(scan, sq, objs:get(i), dx * dx + dy * dy)
    end
end

local function auraPlayer()
    local player = (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer())
    if not player or (player.isDead and player:isDead()) then return nil end
    return player
end

local function tickAura(ctx, now)
    if ctx.shrineCount() == 0 then return end
    now = now or nowMs()
    if now - ctx.lastAuraMs < AURA_INTERVAL_MS then return end
    ctx.lastAuraMs = now

    local player = auraPlayer()
    if not player then return end
    local cell = getCell and getCell()
    if not cell or not cell.getGridSquare then return end

    local scan = { ctx = ctx, player = player, cell = cell, handled = {}, px = math.floor(player:getX()),
        py = math.floor(player:getY()), pz = math.floor(player:getZ()) }
    for dx = -SCAN_RADIUS, SCAN_RADIUS do
        for dy = -SCAN_RADIUS, SCAN_RADIUS do
            scanSquare(scan, dx, dy)
        end
    end
end

-- Consume-on-Read Registry (destroys single-use Holos / Tomes after finishing ISReadABook) -----------------------

local function ruleMatches(rule, ft, item, character)
    if type(rule.match) == "string" then
        return ft:sub(1, #rule.match) == rule.match
    end
    local ok, res = pcall(rule.match, item, character)
    return ok and res == true
end

local function removeItem(character, item)
    local cont = (item.getContainer and item:getContainer())
        or (character.getInventory and character:getInventory())
    if cont and cont.Remove then
        cont:Remove(item)
        if sendRemoveItemFromContainer then
            pcall(sendRemoveItemFromContainer, cont, item)
        end
    end
end

local function consume(ctx, rule, character, item, ft)
    removeItem(character, item)
    if rule.message and character.Say then
        character:Say(rule.message)
    end
    if type(rule.onConsumed) == "function" then
        local ok, err = pcall(rule.onConsumed, character, item)
        if not ok then ctx.log("consume_on_read_callback_failed", { item = ft, error = tostring(err) }) end
    end
    ctx.log("item_consumed_on_read", { item = ft })
end

local function checkConsumeOnRead(ctx, character, item)
    if not character or not item then return false end
    local ft = item.getFullType and item:getFullType() or ""
    for _, rule in ipairs(ctx.consumeRules) do
        if ruleMatches(rule, ft, item, character) then
            consume(ctx, rule, character, item, ft)
            return true
        end
    end
    return false
end

local function installReadHook(SH)
    if not ISReadABook or ISReadABook._sfConsumeHooked then return end
    local orig = ISReadABook.complete
    if type(orig) ~= "function" then return end
    ISReadABook._sfConsumeHooked = true
    ISReadABook.complete = function(self, ...)
        local res = orig(self, ...)
        if self and self.character and self.item then
            SH.checkConsumeOnRead(self.character, self.item)
        end
        return res
    end
end

-- deps: SH (SF._Shrines), log, resolveNum, resolveBool, shrineCount() (registered shrines), lights() (the
-- current "x,y,z" -> light table), ensureSound(x, y, z, name, volume), stopSoundAt(key).
-- Returns { reset = fn }: forgets the consume rules and the last tick time (for SH.reset).
function Aura.setup(SF, deps)
    local SH = deps.SH
    local ctx = { SF = SF, log = deps.log, resolveNum = deps.resolveNum, resolveBool = deps.resolveBool,
        shrineCount = deps.shrineCount, lights = deps.lights, ensureSound = deps.ensureSound,
        stopSoundAt = deps.stopSoundAt, lastAuraMs = 0, consumeRules = {} }

    function SH.tickAura(now)
        return tickAura(ctx, now)
    end

    if Events and Events.OnTick then
        Events.OnTick.Add(function() SH.tickAura() end)
    end

    -- consumeRules: { { match = fn_or_prefix, message = str, onConsumed = fn }, ... }
    function SF.registerConsumeOnRead(matchFnOrPrefix, message, onConsumed)
        if type(matchFnOrPrefix) ~= "function" and type(matchFnOrPrefix) ~= "string" then
            error("StyleFramework.registerConsumeOnRead: expected function or fullType prefix string", 2)
        end
        ctx.consumeRules[#ctx.consumeRules + 1] = { match = matchFnOrPrefix, message = message,
            onConsumed = onConsumed }
        return true
    end

    function SH.checkConsumeOnRead(character, item)
        return checkConsumeOnRead(ctx, character, item)
    end

    if Events and Events.OnGameStart then
        Events.OnGameStart.Add(function() installReadHook(SH) end)
    end
    installReadHook(SH)

    SH.repelZombiesAround = function(sx, sy, sz, radius)
        return repelZombiesAround(SF, sx, sy, sz, radius)
    end
    SH.applySleepHealing = function(player, aura)
        return applySleepHealing(ctx, player, aura)
    end

    return {
        reset = function()
            ctx.consumeRules = {}
            ctx.lastAuraMs = 0
        end,
    }
end

return Aura
