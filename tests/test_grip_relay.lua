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
    local c = { sets = {}, opts = opts }
    function c:getPrimaryHandItem() return opts.weapon end
    function c:getPlayerNum() return num end
    function c:isPlayerMoving() return opts.moving end
    function c:isAiming() return opts.aiming end
    function c:isSneaking() return opts.sneaking end
    function c:getVariableBoolean(name) return name == "PerformingAction" and opts.performing == true end
    function c:getCharacterActions()
        return { isEmpty = function() return not opts.queued end }
    end
    function c:isLocalPlayer() return opts.remote ~= true end
    function c:setVariable(name, value) self.sets[#self.sets + 1] = name .. "=" .. tostring(value) end
    c.isPlayer = opts.notPlayer ~= true
    return c
end

-- One tick with the SF getters answering from opts; returns "sets | calls".
local function tickWith(T, c)
    local opts, calls = c.opts, {}
    c.sets = {}
    local fns = {
        isGuarding = function() return opts.guarding end,
        getGuardPose = function(_, weapon) return weapon == opts.weapon and opts.guardPose or nil end,
        isMeleeWeapon = function(weapon) return weapon ~= nil and opts.melee end,
        getRestPose = function() return opts.restPose end,
        getSneakPose = function() return opts.sneakPose end,
        getAimPose = function() return opts.aimPose end,
        isDodging = function() return opts.dodging end,
    }
    if opts.noDodge then fns.isDodging = false end
    local restore = stubSF(T.SF, fns, calls)
    guarded(function() T.SF.guardPoseTick(c) end, restore)
    return table.concat(c.sets, ",") .. " | " .. table.concat(calls, ",")
end

local POSES = { guardPose = { id = "t.guard" }, restPose = { id = "t.rest" }, sneakPose = { id = "t.sneak" },
    aimPose = { id = "t.aim" } }

local function opts(extra)
    local o = { weapon = { fullType = "Base.Test" }, melee = true }
    for k, v in pairs(POSES) do o[k] = v end
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

local GUARD_CASES = {
    { 401, { notPlayer = true }, " | ", "not an IsoPlayer: nothing is set or asked" },
    { 402, { remote = true }, " | ", "a remote player: nothing is set or asked" },
    { 403, { guarding = true },
        "SFGuardPose=t.guard,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,getGuardPose," ..
        "isMeleeWeapon,isDodging", "guarding, standing: the guard pose, the others cleared" },
    { 404, { guarding = true, guardPose = false },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,getGuardPose,isMeleeWeapon," ..
        "isDodging", "guarding with no guard pose: SFGuardPose is \"\"" },
    { 405, { guarding = true, moving = true },
        "SFGuardPose=t.guard,SFWalking=true,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,getGuardPose," ..
        "isMeleeWeapon,isDodging", "guarding, walking: SFWalking true" },
    { 406, { moving = 1 },
        "SFGuardPose=,SFWalking=false,SFRestPose=t.rest,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon," ..
        "getRestPose,isDodging", "a truthy non-true isPlayerMoving is not walking: the rest pose" },
    { 407, {},
        "SFGuardPose=,SFWalking=false,SFRestPose=t.rest,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon," ..
        "getRestPose,isDodging", "still with a melee weapon: the rest pose" },
    { 408, { sneaking = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=t.sneak,SFAimPose= | isGuarding,isMeleeWeapon," ..
        "getSneakPose,isDodging", "still and sneaking: the sneak pose" },
    { 409, { restPose = false },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,getRestPose," ..
        "isDodging", "still with no rest pose: \"\"" },
    { 410, { moving = true },
        "SFGuardPose=,SFWalking=true,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "walking: no rest pose" },
    { 411, { performing = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "acting (PerformingAction): no rest pose" },
    { 412, { queued = true, aiming = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "acting (a queued action), aiming: no aim pose" },
    { 413, { melee = false },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "no melee weapon: no rest pose" },
    { 414, { aiming = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose=t.aim | isGuarding,isMeleeWeapon," ..
        "isDodging,getAimPose", "aiming a melee weapon: the aim pose (isDodging nil: not dodging)" },
    { 419, { aiming = true, noDodge = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose=t.aim | isGuarding,isMeleeWeapon," ..
        "getAimPose", "aiming with no SF.isDodging: the aim pose" },
    { 415, { aiming = true, dodging = true },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "aiming while dodging: no aim pose" },
    { 416, { aiming = true, dodging = 1 },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose=t.aim | isGuarding,isMeleeWeapon," ..
        "isDodging,getAimPose", "a truthy non-true isDodging is not dodging" },
    { 417, { aiming = true, guarding = true },
        "SFGuardPose=t.guard,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,getGuardPose," ..
        "isMeleeWeapon,isDodging", "aiming with the guard up: the guard pose, no aim pose" },
    { 418, { aiming = true, melee = false },
        "SFGuardPose=,SFWalking=false,SFRestPose=,SFSneakPose=,SFAimPose= | isGuarding,isMeleeWeapon,isDodging",
        "aiming without a melee weapon: no aim pose" },
}

local function guardPoseCases(T)
    for _, case in ipairs(GUARD_CASES) do
        local o = opts(case[2])
        for _, k in ipairs({ "guardPose", "restPose", "sneakPose", "aimPose" }) do
            if o[k] == false then o[k] = nil end
        end
        local got = tickWith(T, poser(case[1], o))
        T.check(got == case[3], "guardPoseTick: " .. case[4] .. " (" .. got .. ")")
    end
end

-- Repeated ticks: only a change is set; SFWalking follows each move.
local function guardPoseDedup(T)
    local check = T.check
    local c = poser(430, opts({ guarding = true }))
    tickWith(T, c)
    local again = tickWith(T, c)
    check(again == " | isGuarding,getGuardPose,isMeleeWeapon,isDodging", "guardPoseTick: an unchanged tick sets "
        .. "nothing (" .. again .. ")")
    c.opts.moving = true
    local walk = tickWith(T, c)
    check(walk == "SFWalking=true | isGuarding,getGuardPose,isMeleeWeapon,isDodging",
        "guardPoseTick: a step sets SFWalking (" .. walk .. ")")
    c.opts.moving, c.opts.guarding = false, false
    local down = tickWith(T, c)
    check(down == "SFGuardPose=,SFWalking=false,SFRestPose=t.rest | isGuarding,isMeleeWeapon,getRestPose,isDodging",
        "guardPoseTick: the guard down and still: the rest pose (" .. down .. ")")
    check(T.SF.getShownGuardPose(c) == "" and T.SF.getShownRestPose(c) == "t.rest" and
        T.SF.getShownGuardWalking(c) == false and T.SF.getShownSneakPose(c) == "" and T.SF.getShownAimPose(c) == "",
        "guardPoseTick: the shown poses are kept for the relay")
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
    "getShownRestPose", "getShownSneakPose", "getShownAimPose", "getActiveGuardAbilityId", "getActiveLayers" }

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
    "primaryLayer=string:;restPose=string:;secondary=string:;secondaryLayer=string:;sneakPose=string:"
local ALL_CALLS = "getNextMove,isHeavyMode,isGuarding,getShownGuardPose,getShownGuardWalking,getShownRestPose," ..
    "getShownSneakPose,getShownAimPose,getActiveGuardAbilityId,getActiveLayers,getActiveStyle,getActiveStyle," ..
    "getActiveStyle"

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
        getShownAimPose = "t.aim", getActiveGuardAbilityId = "sf_block",
        getActiveLayers = { primary = "lay.p", both = "lay.b" } }
    local got, calls = snapWith(T, Relay, full, { primary = { id = "st_main" }, secondary = { id = "st_off" } })
    check(got == "aimPose=string:t.aim;both=string:;bothLayer=string:lay.b;guard=boolean:true;" ..
        "guardAbility=string:sf_block;guardPose=string:sf.guard_1h;guardWalking=boolean:true;heavy=boolean:true;" ..
        "move=string:a2;primary=string:st_main;primaryLayer=string:lay.p;restPose=string:t.rest;" ..
        "secondary=string:st_off;secondaryLayer=string:;sneakPose=string:t.sneak" and calls == ALL_CALLS,
        "snapshot: both hands, heavy, guard, layers, block ability: every field (" .. got .. ")")
    got = snapWith(T, Relay, { getNextMove = "h1", isHeavyMode = 1, getActiveLayers = {} }, { both = { id = "two" } })
    check(got == "aimPose=string:;both=string:two;bothLayer=string:;guard=boolean:false;guardAbility=string:;" ..
        "guardPose=string:;guardWalking=boolean:false;heavy=number:1;move=string:h1;primary=string:;" ..
        "primaryLayer=string:;restPose=string:;secondary=string:;secondaryLayer=string:;sneakPose=string:",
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
    snapshotDefaults(T, Relay)
    snapshotStates(T, Relay)
    snapshotRoundTrip(T, Relay)
end
