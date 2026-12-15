-- Statuses (moved from SF_Powers.lua): timed statuses on a character, kept where the world is kept. SF_Powers.lua
-- requires this file and calls setup(SF, deps) where the section used to be; setup defines SF.applyStatus,
-- SF.hasStatus, SF.forgetCharacter, SF.clearStatus, Powers.statusTick, Powers.pacified and Powers.pacifiedGuard, and
-- adds the "sf_pacified" hit guard. Loaded on its own it defines and registers nothing.
--   deps: { Powers, Npcs, log, sameBody, bodyData, pushes } (SF_Powers.lua's own: the pushes list is shared)
local Statuses = {}

local MIND = { calm = true, fleeing = true }
local KNOWN = { frozen = true, calm = true, fleeing = true, unaware = true }

-- calm and fleeing for any NPC or animal: its hits do nothing (the guard below), a zombie body forgets its target, an
-- animal is banned from attacking and un-alerted, and a fleeing zombie or animal is walked away from the source.
local function defaultMind(target, name, source)
    if instanceof(target, "IsoZombie") then
        target:setTarget(nil)
    end
    local undo = function() end
    if instanceof(target, "IsoAnimal") then
        local banned = target.isBannedAttacking and target:isBannedAttacking() or false
        if target.setBannedAttacking then target:setBannedAttacking(true) end
        if target.setIsAlerted then pcall(target.setIsAlerted, target, false) end
        undo = function()
            if target.setBannedAttacking then target:setBannedAttacking(banned) end
        end
    end
    local flee = nil
    if name == "fleeing" and source and (instanceof(target, "IsoZombie") or instanceof(target, "IsoAnimal")) then
        flee = { fromX = source:getX(), fromY = source:getY(), nextMs = 0 }
    end
    return undo, nil, flee
end

local function defaultFreeze(target)
    if instanceof(target, "IsoZombie") then
        -- Useless only stops it choosing a target, so it also loses the one it has and is held where it stands.
        local was = target:isUseless()
        target:setUseless(true)
        target:setTarget(nil)
        return function() if not target:isDead() then target:setUseless(was) end end,
            { x = target:getX(), y = target:getY(), zombie = true }
    end
    local x, y = target:getX(), target:getY()
    local banned = target.isBannedAttacking and target:isBannedAttacking() or false
    if target.setBannedAttacking then target:setBannedAttacking(true) end
    return function()
        if target.setBannedAttacking then target:setBannedAttacking(banned) end
    end, { x = x, y = y }
end

-- Starts a status its NPC kind's way, else the default: undo, hold, flee (undo nil: refused).
local function start(ctx, target, name, ms, source)
    local Npcs = ctx.Npcs
    local ok, done = Npcs.callKind(target, "status", target, name, true, ms, source)
    if ok and done then
        return function() Npcs.callKind(target, "status", target, name, false, 0, source) end
    elseif name == "frozen" then
        return defaultFreeze(target)
    elseif MIND[name] and (ctx.SF.isNpc(target) or ctx.SF.isAnimal(target)) then
        return defaultMind(target, name, source)
    elseif name == "unaware" and source and ctx.SF.isMindless(target) then
        return function() end
    end
    return nil
end

local function applyStatus(ctx, target, name, ms, source)
    if not KNOWN[name] then
        return false, "unknown"
    end
    if not target or target:isDead() then
        return false, "dead"
    end
    if MIND[name] and ctx.SF.isMindless(target) then
        return false, "mindless"
    end
    local now = getTimestampMs()
    local mine = ctx.statuses[target]
    local entry = mine and mine[name]
    if entry then
        entry.untilMs = math.max(entry.untilMs, now + ms)
        entry.source = source or entry.source
        return true
    end
    local undo, hold, flee = start(ctx, target, name, ms, source)
    if not undo then
        return false, "refused"
    end
    if not mine then
        mine = {}
        ctx.statuses[target] = mine
    end
    mine[name] = { untilMs = now + ms, undo = undo, hold = hold, flee = flee, source = source,
        md = ctx.bodyData(target) }
    ctx.count = ctx.count + 1
    ctx.log("status_applied", { status = name, ms = ms, npc = ctx.SF.npcKind(target) or "-" })
    return true
end

local function finish(ctx, mine, name)
    local entry = mine[name]
    mine[name] = nil
    ctx.count = ctx.count - 1
    if entry.undo then
        pcall(entry.undo)
    end
end

-- Before a mod removes a body (a test's zombie, say): its statuses ended (put back) and its pushes dropped, so
-- nothing acts on the body once the game hands it out again.
local function forgetCharacter(ctx, target)
    local mine = ctx.statuses[target]
    if mine then
        for name in pairs(mine) do finish(ctx, mine, name) end
        ctx.statuses[target] = nil
    end
    local pushes = ctx.pushes
    for i = #pushes, 1, -1 do
        if pushes[i].target == target then table.remove(pushes, i) end
    end
end

-- A fleeing body walks away from the source, every Powers.FLEE_EVERY_MS.
local function fleeStep(Powers, target, f, now)
    if f and now >= f.nextMs then
        f.nextMs = now + Powers.FLEE_EVERY_MS
        local dx, dy = target:getX() - f.fromX, target:getY() - f.fromY
        local l = math.sqrt(dx * dx + dy * dy)
        if l > 0.01 then
            target:pathToLocationF(target:getX() + dx / l * Powers.FLEE_TILES,
                target:getY() + dy / l * Powers.FLEE_TILES, target:getZ())
        end
    end
end

-- A status still on: held where it stood, no target for a mind status on a zombie body, and fleeing.
local function keep(ctx, target, name, entry, now)
    if entry.hold then
        target:setX(entry.hold.x)
        target:setY(entry.hold.y)
        if entry.hold.zombie then target:setTarget(nil) end
    end
    if MIND[name] and instanceof(target, "IsoZombie") then
        target:setTarget(nil)
    end
    -- Unaware of one character: it drops them each time it finds them, and goes after anyone else as usual.
    if name == "unaware" and target:getTarget() == entry.source then
        target:setTarget(nil)
    end
    fleeStep(ctx.Powers, target, entry.flee, now)
end

-- One target's statuses on a tick: true when any is still on.
local function tickTarget(ctx, target, mine, now)
    local dead = target:isDead()
    local any = false
    for name, entry in pairs(mine) do
        if not ctx.sameBody(target, entry.md) then
            -- Gone from the world, or someone else now: dropped, nothing put back on whoever it is.
            mine[name] = nil
            ctx.count = ctx.count - 1
            ctx.log("status_dropped", { status = name, why = "body_gone" })
        elseif dead or now >= entry.untilMs then
            finish(ctx, mine, name)
        else
            any = true
            keep(ctx, target, name, entry, now)
        end
    end
    return any
end

local function statusTick(ctx)
    if ctx.count <= 0 then
        return
    end
    local now = getTimestampMs()
    for target, mine in pairs(ctx.statuses) do
        if not tickTarget(ctx, target, mine, now) then
            ctx.statuses[target] = nil
        end
    end
end

function Statuses.setup(SF, deps)
    local Powers = deps.Powers
    local ctx = { SF = SF, Powers = Powers, Npcs = deps.Npcs, log = deps.log, sameBody = deps.sameBody,
        bodyData = deps.bodyData, pushes = deps.pushes, statuses = {}, count = 0 } -- statuses: target -> name -> entry

    function SF.applyStatus(target, name, ms, source)
        return applyStatus(ctx, target, name, ms, source)
    end

    function SF.hasStatus(target, name)
        local mine = ctx.statuses[target]
        return mine ~= nil and mine[name] ~= nil
    end

    function SF.forgetCharacter(target)
        forgetCharacter(ctx, target)
    end

    function SF.clearStatus(target, name)
        local mine = ctx.statuses[target]
        if mine and mine[name] then
            finish(ctx, mine, name)
        end
    end

    function Powers.statusTick()
        statusTick(ctx)
    end

    -- A calm or fleeing NPC's hits do nothing, whatever mod lands them.
    function Powers.pacified(character)
        return character ~= nil and (SF.hasStatus(character, "calm") or SF.hasStatus(character, "fleeing"))
    end

    function Powers.pacifiedGuard(hit)
        if hit.attacker and Powers.pacified(hit.attacker) then
            return true
        end
    end

    if SF.addHitGuard then
        SF.addHitGuard("sf_pacified", Powers.pacifiedGuard)
    end
end

return Statuses
