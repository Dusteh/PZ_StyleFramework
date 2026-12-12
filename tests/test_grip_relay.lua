-- Characterization tests for SF_Grip.lua's SF.guardPoseTick (the guard/rest/sneak/aim pose variables, SFWalking,
-- the per-player dedup, guarding/aiming/dodging/acting/melee gates and the SF calls each path makes) and
-- SF_Relay.lua's Relay.snapshot (every field, its value and type, for representative player states, with the
-- getters missing or answering nil/false). They extend test_03_moves.lua (guard poses) and test_10_combat_block.lua
-- (the relay's guard ability) with the paths those don't pin.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, Item, SF, ...).

-- Runs body(), then restore(), rethrowing any error once the globals are back.
local function guarded(body, restore)
    local ok, err = pcall(body)
    restore()
    if not ok then error(err, 0) end
end

-- Replaces SF[name] for each entry of fns (false: removes it), logging every call; returns the restore function.
local function stubSF(SF, fns, calls)
    local saved, names = {}, {}
    for name, fn in pairs(fns) do
        names[#names + 1] = name
        saved[name] = SF[name]
        if fn == false then
            SF[name] = nil
        else
            SF[name] = function(...)
                calls[#calls + 1] = name
                return fn(...)
            end
        end
    end
    return function()
        for _, name in ipairs(names) do SF[name] = saved[name] end
    end
end

-- guardPoseTick ----------------------------------------------------------------------------------------------------

-- A bare local player that logs every setVariable, as "Name=value".
local function poser(num, opts)
    local c = { sets = {}, vars = {}, opts = opts }
    function c:getPrimaryHandItem() return opts.weapon end
    function c:getSecondaryHandItem() return nil end
    function c:getVariableFloat(name, default) return opts.floats and opts.floats[name] or default end
    function c:getPlayerNum() return num end
    function c:isPlayerMoving() return opts.moving end
    function c:isAiming() return opts.aiming end
    function c:isSneaking() return opts.sneaking end
    function c:getVariableBoolean(name)
        return name == "PerformingAction" and opts.performing == true
            or name == "nearWallCrouching" and opts.low == true
    end
    function c:getCharacterActions()
        return { isEmpty = function() return not opts.queued end }
    end
    function c:isLocalPlayer() return opts.remote ~= true end
    function c:setVariable(name, value) self.sets[#self.sets + 1] = name .. "=" .. tostring(value) end
    c.isPlayer = opts.notPlayer ~= true
    return c
end

-- One tick with the SF getters answering from opts; returns what it set: "R=t.rest,W" (the poses that aren't "", by
-- their initials, and W while SFWalking).
local SHORT = { SFGuardPose = "G", SFRestPose = "R", SFSneakPose = "S", SFWalkPose = "K", SFSneakWalkPose = "SK",
    SFAimPose = "A" }
local ORDER = { "SFGuardPose", "SFRestPose", "SFSneakPose", "SFWalkPose", "SFSneakWalkPose", "SFAimPose" }
local function tickWith(T, c)
    local opts = c.opts
    c.sets = {}
    local function pose(name)
        return function(_, hold) return hold == "Base.Test" and opts[name] or nil end
    end
    local fns = {
        getHold = function() return "Base.Test" end,
        posesBlocked = function() return opts.blocked == true end,
        isGuarding = function() return opts.guarding end,
        isMeleeWeapon = function(weapon) return weapon ~= nil and opts.melee end,
        isPoseHold = function() return opts.madeFor == true end,
        getGuardPose = pose("guardPose"), getRestPose = pose("restPose"), getSneakPose = pose("sneakPose"),
        getWalkPose = pose("walkPose"), getSneakWalkPose = pose("sneakWalkPose"), getAimPose = pose("aimPose"),
        isDodging = function() return opts.dodging end,
    }
    if opts.noDodge then fns.isDodging = false end
    local restore = stubSF(T.SF, fns, {})
    guarded(function() T.SF.guardPoseTick(c) end, restore)
    local set = {}
    for _, line in ipairs(c.sets) do
        local name, value = line:match("^(.-)=(.*)$")
        c.vars[name], set[#set + 1] = value, name
    end
    local out = {}
    for _, name in ipairs(ORDER) do
        if c.vars[name] ~= "" and c.vars[name] ~= nil then out[#out + 1] = SHORT[name] .. "=" .. c.vars[name] end
    end
    if c.vars.SFWalking == "true" then out[#out + 1] = "W" end
    return table.concat(out, ","), #set
end

local POSES = { guardPose = { id = "t.guard" }, restPose = { id = "t.rest" }, sneakPose = { id = "t.sneak" },
    walkPose = { id = "t.walk" }, sneakWalkPose = { id = "t.sneakwalk" }, aimPose = { id = "t.aim" } }

local function opts(extra)
    local o = { weapon = { fullType = "Base.Test" }, melee = true }
    for k, v in pairs(POSES) do o[k] = v end
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

local GUARD_CASES = {
    { 401, { notPlayer = true }, "", "not an IsoPlayer: nothing is set" },
    { 402, { remote = true }, "", "a remote player: nothing is set" },
    { 403, { guarding = true }, "G=t.guard", "guarding, standing: only the guard pose" },
    { 404, { guarding = true, guardPose = false }, "", "guarding with stock's guard: no pose" },
    { 405, { guarding = true, moving = true }, "G=t.guard,W", "guarding, walking: SFWalking true, no walk pose" },
    { 406, { moving = 1 }, "R=t.rest", "a truthy non-true isPlayerMoving is not walking: the rest pose" },
    { 407, {}, "R=t.rest", "still with a melee weapon: the rest pose" },
    { 408, { sneaking = true }, "S=t.sneak", "still and sneaking: the sneak pose" },
    { 409, { restPose = false }, "", "still with stock's rest: no pose" },
    { 410, { moving = true }, "K=t.walk,W", "walking: the walk pose" },
    { 420, { moving = true, walkPose = false }, "W", "walking with stock's walk: no pose, whatever the rest is" },
    { 421, { moving = true, sneaking = true }, "SK=t.sneakwalk,W", "walking crouched: the sneak walk" },
    { 422, { moving = true, floats = { WalkInjury = 0.5 } }, "W", "limping: the game's limp" },
    { 428, { moving = true, floats = { WalkInjury = 0.5 }, walkPose = { id = "t.limps", limps = true } }, "K=t.limps,W",
        "limping, with a walk that has its own limps" },
    { 423, { blocked = true, guarding = true }, "", "a pose blocker: no guard pose" },
    { 424, { blocked = true }, "", "a pose blocker: no rest pose" },
    { 411, { performing = true }, "", "acting (PerformingAction): no rest pose" },
    { 412, { queued = true, aiming = true }, "", "acting (a queued action), aiming: no aim pose" },
    { 413, { melee = false }, "", "no melee weapon: no rest pose" },
    { 425, { melee = false, madeFor = true }, "", "no melee weapon: not a pose for any weapon" },
    { 426, { melee = false, madeFor = true, restPose = { id = "t.made", holds = {} } }, "R=t.made",
        "no melee weapon, a pose made for what's held (a book in the off hand)" },
    { 414, { aiming = true }, "A=t.aim", "aiming a melee weapon: the aim pose (isDodging nil: not dodging)" },
    { 427, { aiming = true, moving = true }, "A=t.aim,W", "aiming on the move: the aim pose, no walk pose" },
    { 419, { aiming = true, noDodge = true }, "A=t.aim", "aiming with no SF.isDodging: the aim pose" },
    { 415, { aiming = true, dodging = true }, "", "aiming while dodging: no aim pose" },
    { 416, { aiming = true, dodging = 1 }, "A=t.aim", "a truthy non-true isDodging is not dodging" },
    { 417, { aiming = true, guarding = true }, "G=t.guard", "aiming with the guard up: the guard pose, no aim pose" },
    { 418, { aiming = true, melee = false }, "", "aiming without a melee weapon: no aim pose" },
}

local function guardPoseCases(T)
    for _, case in ipairs(GUARD_CASES) do
        local o = opts(case[2])
        for k in pairs(POSES) do
            if o[k] == false then o[k] = nil end
        end
        local got = tickWith(T, poser(case[1], o))
        T.check(got == case[3], "guardPoseTick: " .. case[4] .. " (" .. got .. ")")
    end
end

-- Repeated ticks: only a change is set; what shows follows each move.
local function guardPoseDedup(T)
    local check = T.check
    local c = poser(430, opts({ guarding = true }))
    tickWith(T, c)
    local _, sets = tickWith(T, c)
    check(sets == 0, "guardPoseTick: an unchanged tick sets nothing (" .. sets .. ")")
    c.opts.moving = true
    local walk
    walk, sets = tickWith(T, c)
    check(walk == "G=t.guard,W" and sets == 1, "guardPoseTick: a step sets SFWalking alone (" .. walk .. ")")
    c.opts.moving, c.opts.guarding = false, false
    local down = tickWith(T, c)
    check(down == "R=t.rest", "guardPoseTick: the guard down and still: the rest pose (" .. down .. ")")
    check(T.SF.getShownGuardPose(c) == "" and T.SF.getShownRestPose(c) == "t.rest" and
        T.SF.getShownGuardWalking(c) == false and T.SF.getShownSneakPose(c) == "" and T.SF.getShownAimPose(c) == ""
        and T.SF.getShownWalkPose(c) == "" and T.SF.getShownSneakWalkPose(c) == "",
        "guardPoseTick: the shown poses are kept for the relay")
end

-- A walk pose plays at the speed the game's own blend of walks would move at.
local function walkSpeed(T)
    local check = T.check
    local c = poser(431, opts({ moving = true, floats = { WalkSpeed = 1 } }))
    tickWith(T, c)
    check(tonumber(c.vars.SFWalkScale) == 1.04, "walk pose: unburdened, the game's walk speed")
    c.opts.floats.WalkSpeed = 0.99
    local _, sets = tickWith(T, c)
    check(sets == 0, "walk pose: a tiny change of speed isn't set")
    c.opts.floats.WalkSpeed = 0
    tickWith(T, c)
    check(math.abs(tonumber(c.vars.SFWalkScale) - 0.65) < 0.001, "walk pose: overloaded, the game's slow walk")
    c.opts.sneaking, c.opts.floats.sneakLimpSpeedScale = true, 0.8
    tickWith(T, c)
    check(math.abs(tonumber(c.vars.SFSneakWalkScale) - 0.6) < 0.001, "sneak walk pose: the same, on the sneak's speed")
    c.opts.low = true
    tickWith(T, c)
    check(math.abs(tonumber(c.vars.SFSneakWalkScale) - 0.64) < 0.001,
        "sneak walk pose: low by a wall, that walk's speed")
end

-- Relay.snapshot ---------------------------------------------------------------------------------------------------

-- Every key of a snapshot with its type and value, sorted: "key=type:value;...".
local function dump(state)
    local keys = {}
    for k in pairs(state) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. type(state[k]) .. ":" .. tostring(state[k]) end
    return table.concat(parts, ";")
end

local GETTERS = { "getNextMove", "isHeavyMode", "isGuarding", "getShownGuardPose", "getShownGuardWalking",
    "getShownRestPose", "getShownSneakPose", "getShownAimPose", "getShownWalkPose", "getShownSneakWalkPose",
    "getActiveGuardAbilityId", "getActiveLayers" }

-- A snapshot with the getters answering from answers (missing from answers: the getter is removed).
local function snapWith(T, Relay, answers, styles)
    local fns, calls = {}, {}
    for _, name in ipairs(GETTERS) do
        if answers[name] == nil then
            fns[name] = false
        else
            local value = answers[name]
            fns[name] = function() if value == "nil" then return nil end return value end
        end
    end
    fns.getActiveStyle = function(_, slot) return styles[slot] end
    local restore = stubSF(T.SF, fns, calls)
    local state
    guarded(function() state = Relay.snapshot({}) end, restore)
    return dump(state), table.concat(calls, ",")
end

local EMPTY = "aimPose=string:;both=string:;bothLayer=string:;guard=boolean:false;guardAbility=string:;" ..
    "guardPose=string:;guardWalking=boolean:false;heavy=boolean:false;move=string:;primary=string:;" ..
    "primaryLayer=string:;restPose=string:;secondary=string:;secondaryLayer=string:;sneakPose=string:;" ..
    "sneakWalkPose=string:;walkPose=string:"
local ALL_CALLS = "getNextMove,isHeavyMode,isGuarding,getShownGuardPose,getShownGuardWalking,getShownRestPose," ..
    "getShownSneakPose,getShownAimPose,getShownWalkPose,getShownSneakWalkPose,getActiveGuardAbilityId," ..
    "getActiveLayers," ..
    "getActiveStyle,getActiveStyle,getActiveStyle"

local function nils()
    local answers = {}
    for _, name in ipairs(GETTERS) do answers[name] = "nil" end
    return answers
end

local function snapshotDefaults(T, Relay)
    local check = T.check
    local got, calls = snapWith(T, Relay, {}, {})
    check(got == EMPTY and calls == "getActiveStyle,getActiveStyle,getActiveStyle",
        "snapshot: no getters, no style: every field its default (" .. got .. " | " .. calls .. ")")
    got, calls = snapWith(T, Relay, nils(), {})
    check(got == EMPTY and calls == ALL_CALLS, "snapshot: getters answering nil: the defaults (" .. got .. ")")
    local falses = {}
    for _, name in ipairs(GETTERS) do falses[name] = false end
    got, calls = snapWith(T, Relay, falses, {})
    check(got == EMPTY and calls == ALL_CALLS, "snapshot: getters answering false: the defaults (" .. got .. ")")
end

local function snapshotStates(T, Relay)
    local check = T.check
    local full = { getNextMove = "a2", isHeavyMode = true, isGuarding = true, getShownGuardPose = "sf.guard_1h",
        getShownGuardWalking = true, getShownRestPose = "t.rest", getShownSneakPose = "t.sneak",
        getShownAimPose = "t.aim", getShownWalkPose = "t.walk", getShownSneakWalkPose = "t.sneakwalk",
        getActiveGuardAbilityId = "sf_block",
        getActiveLayers = { primary = "lay.p", both = "lay.b" } }
    local got, calls = snapWith(T, Relay, full, { primary = { id = "st_main" }, secondary = { id = "st_off" } })
    check(got == "aimPose=string:t.aim;both=string:;bothLayer=string:lay.b;guard=boolean:true;" ..
        "guardAbility=string:sf_block;guardPose=string:sf.guard_1h;guardWalking=boolean:true;heavy=boolean:true;" ..
        "move=string:a2;primary=string:st_main;primaryLayer=string:lay.p;restPose=string:t.rest;" ..
        "secondary=string:st_off;secondaryLayer=string:;sneakPose=string:t.sneak;" ..
        "sneakWalkPose=string:t.sneakwalk;walkPose=string:t.walk" and calls == ALL_CALLS,
        "snapshot: both hands, heavy, guard, layers, block ability: every field (" .. got .. ")")
    got = snapWith(T, Relay, { getNextMove = "h1", isHeavyMode = 1, getActiveLayers = {} }, { both = { id = "two" } })
    check(got == "aimPose=string:;both=string:two;bothLayer=string:;guard=boolean:false;guardAbility=string:;" ..
        "guardPose=string:;guardWalking=boolean:false;heavy=number:1;move=string:h1;primary=string:;" ..
        "primaryLayer=string:;restPose=string:;secondary=string:;secondaryLayer=string:;sneakPose=string:;" ..
    "sneakWalkPose=string:;walkPose=string:",
        "snapshot: a two-handed style, a truthy heavy answer kept as is (" .. got .. ")")
end

-- A real local player's snapshot round-trips through Relay.clean with the same fields.
local function snapshotRoundTrip(T, Relay)
    local p = T.Player(440)
    function p:isRecipeKnown() return false end
    T.SF.initVariables(p)
    local state = Relay.snapshot(p)
    local cleaned = Relay.clean(state)
    T.check(cleaned ~= nil and dump(cleaned) == dump(state) and Relay.same(state, cleaned),
        "snapshot: a real player's state passes Relay.clean unchanged (" .. dump(state) .. ")")
end

return function(T)
    local Relay = require "StyleFramework/SF_Relay"
    guardPoseCases(T)
    guardPoseDedup(T)
    walkSpeed(T)
    snapshotDefaults(T, Relay)
    snapshotStates(T, Relay)
    snapshotRoundTrip(T, Relay)
end
