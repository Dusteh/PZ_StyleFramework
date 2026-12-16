-- Attacks: a style's combo chain and heavy attack on top of the game's own melee attack.
--
-- The game still does the attack (aim, click, hit, damage, reach, hit reactions). The framework only keeps SFMove
-- set to the move the next swing plays, and AnimSet nodes pick their clip by it (a library move by SFMove alone, a
-- style's own move by SFMove plus its slot's style variable). The chain is the player's own when they've built one
-- and hold a melee weapon, else the attacking style's combo (SF.getCombo, SF_Moves.lua). So:
--   - each counted swing advances the chain: step 1, step 2, ... then back to step 1. The chain starts over when
--     the player doesn't swing again within `window` seconds of the last swing ending (aiming or not: a player
--     clicking without holding aim isn't aiming between swings);
--   - holding the attack button keeps swinging through the chain, as the game's own does;
--   - with heavy attacks on (SF.setHeavyMode; the client toggles it with the Heavy attacks key, Caps Lock by
--     default), every swing is the next heavy move (heavy.move, or the next of heavy.combo) of the weapon's heavy
--     style (SF.heavyStyle), costs its endurance and fatigue, and restarts the normal chain. With the Continuous
--     heavy attacks option off (the default), a heavy fires only on a fresh click: while the button is held after
--     one, attacking is banned (the game's own bannedAttacking flag, owned carefully so a ban the game set is never
--     cleared) until the button is released. With it on, held swings chain heavies like the normal combo;
--   - a mod can hold attacks for a while (SF.registerAttackHold: Awakened's, while the spell an attack casts
--     recharges), with the same ban. A button kept down attacks again as soon as the hold ends, and the chain goes on
--     from where it was. The game's shove key still works;
--   - a floor attack or a shove is the game's own: it isn't counted, and costs nothing. (The style's nodes need
--     AimFloorAnim false, as the game's own swing nodes do, so the game's floor animations play.)
--   - a mod that does something with each swing registers it (SF.registerSwing) rather than reading the game's
--     OnWeaponSwing: the game fires that for a shove too (the shove key, or a mod shoving, as Push Vehicle does), and
--     only says which it was just after. Registered handlers hear each swing once, with what it was.
-- SFMove only changes between swings, never during one, so a playing swing keeps its node. Between swings the weapon
-- moves to the next step's grip (SF_Grip.lua), which can change the active style; the player's chain carries on
-- through that, and starts over only when its source changes (another style's combo, or the player's chain set).
--
-- The attacking hand is both hands when that slot is live, else the main hand: the off hand doesn't attack.
local SF = require "StyleFramework/SF_Moves" -- SF_API, with the player's own chains (SF.getCombo)
require "StyleFramework/SF_Progression"

local DEFAULT_WINDOW = 1.0
local SWING_TIMEOUT_MS = 5000 -- a swing that never reports finishing (interrupted) stops counting as one

local states = {} -- playerNum -> { step, heavyStep, heavy, move, swinging, swingStart, lastEnd, pending, source,
                  --                button, continuous, clickConsumed, keptDown, hold, holdAbility,
                  --                bannedByUs, banPrior }

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

local function stateOf(character)
    if not isLocal(character) then
        return nil
    end
    local num = character:getPlayerNum()
    local state = states[num]
    if not state then
        state = { step = 1, heavyStep = 1, heavy = false, move = "", swinging = false, swingStart = 0, lastEnd = 0,
            button = false, continuous = false, clickConsumed = false, keptDown = false, hold = false,
            bannedByUs = false, banPrior = false }
        states[num] = state
    end
    return state
end

local function now()
    return getTimestampMs()
end

-- getAttackStyle(character): the style of the hand that attacks (both hands if live, else the main hand) and its
-- slot, when that style has attacks; else nil.
function SF.getAttackStyle(character)
    local loadout = SF.getLoadout(character)
    local slot = loadout.slots.both.live and "both" or "primary"
    local style = SF.getActiveStyle(character, slot)
    if style and style.attacks then
        return style, slot
    end
    return nil
end

-- The next step: the heavy style's next heavy move with heavy attacks on, else the chain's.
local function nextStep(state, heavyStyle, steps)
    local style = heavyStyle
    local attacks = style and style.attacks
    if state.heavy and attacks and attacks.heavy then
        local chain = attacks.heavy.combo
        local name = attacks.heavy.move
        if chain then
            if state.heavyStep > #chain then
                state.heavyStep = 1
            end
            name = chain[state.heavyStep]
        end
        return { ref = style.id .. ":" .. tostring(name), move = name, grip = SF._styleGrip(style), style = style.id,
            heavy = true }
    end
    if not steps or #steps == 0 then
        return nil
    end
    if state.step > #steps then
        state.step = 1
    end
    return steps[state.step]
end

local function isHeavyMove(attacks, move)
    if not attacks.heavy then
        return false
    end
    if attacks.heavy.combo then
        for _, name in ipairs(attacks.heavy.combo) do
            if name == move then
                return true
            end
        end
        return false
    end
    return attacks.heavy.move == move
end

local function setMove(character, state, move)
    if state.move ~= move then
        state.move = move
        character:setVariable(SF.VARIABLES.move, move)
    end
end

-- Re-reads which move comes next and sets SFMove, unless a swing is playing.
local function refresh(character, state)
    if state.swinging then
        return
    end
    local style = SF.getAttackStyle(character)
    local steps, source, sourceWindow = SF.getCombo(character)
    local heavyStyle = SF.heavyStyle(character)
    if not source then
        state.step = 1
        state.source = nil
        if state.heavy and heavyStyle then
            -- No chain, but the weapon has a heavy (its style isn't active in this grip): the heavy still plays.
            state.next = nextStep(state, heavyStyle, nil)
            setMove(character, state, SF.stepMove(character, state.next))
            return
        end
        state.heavyStep = 1
        state.next = nil
        setMove(character, state, "")
        return
    end
    if state.source ~= source then
        state.source = source
        state.step = 1
        state.heavyStep = 1
    end
    local window = (sourceWindow or style and style.attacks.window or DEFAULT_WINDOW) * 1000
    -- Only the window restarts it, not letting go of aim: a player clicking without holding aim isn't aiming
    -- between swings, and their chain must still go on.
    if state.hold and state.lastEnd > 0 then
        state.lastEnd = now() -- attacks are held: the window starts when they aren't
    end
    if state.lastEnd > 0 and now() - state.lastEnd > window then
        state.step = 1
        state.heavyStep = 1
    end
    state.next = nextStep(state, heavyStyle, steps)
    setMove(character, state, SF.stepMove(character, state.next))
end

local attackHolds = {} -- in order: { id, fn }
local swingHandlers = {} -- in order: { id, fn }

-- registerSwing(id, fn): fn(character, weapon, kind) once for each swing a local player starts, on the tick after
-- the game's OnWeaponSwing, once the game has said what it was. kind is "shove" (the shove key, a stomp, or a mod
-- shoving: never the item's attack), "floor" (an attack at the floor) or "attack". It runs before the chain moves
-- on, so SF.getNextMove is still the move this swing plays. Registering an id again replaces its function.
function SF.registerSwing(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then
        error("StyleFramework.registerSwing: expected an id and a function", 2)
    end
    for _, handler in ipairs(swingHandlers) do
        if handler.id == id then
            handler.fn = fn
            return
        end
    end
    swingHandlers[#swingHandlers + 1] = { id = id, fn = fn }
end

-- swingKind(character): what the swing the game just started is: "shove", "floor" or "attack". Only sure from the
-- tick after OnWeaponSwing.
function SF.swingKind(character)
    if character.isDoShove and character:isDoShove() then
        return "shove"
    end
    if character:getVariableBoolean("AimFloorAnim") then
        return "floor"
    end
    return "attack"
end

-- The swing started last, told to every registered handler (each on its own: one failing doesn't stop the rest).
local function tellSwing(character, state)
    local started = state.started
    state.started = nil
    local kind = SF.swingKind(character)
    for _, handler in ipairs(swingHandlers) do
        local ok, err = pcall(handler.fn, character, started.weapon, kind)
        if not ok then
            print("[StyleFramework] swing_handler_failed id=" .. handler.id .. " error=" .. tostring(err))
        end
    end
end

-- registerAttackHold(id, fn): a mod keeps a local player from attacking for a while. fn(character, keptDown) gives true
-- to hold attacks now, and may give a second value, the id of the ability they wait for (its recharge is shown over the
-- player's head); keptDown is true while the attack button has been down since the last swing. It's asked on every
-- update, so it must be quick. The game's shove key isn't held.
function SF.registerAttackHold(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then
        error("StyleFramework.registerAttackHold: expected an id and a function", 2)
    end
    for _, hold in ipairs(attackHolds) do
        if hold.id == id then
            hold.fn = fn
            return
        end
    end
    attackHolds[#attackHolds + 1] = { id = id, fn = fn }
end

local function askHolds(character, state)
    for _, hold in ipairs(attackHolds) do
        local held, ability = hold.fn(character, state.keptDown)
        if held then
            return true, ability
        end
    end
    return false, nil
end

-- attacksHeld(character): whether a mod holds a local player's attacks now, and the ability they wait for, if it says.
function SF.attacksHeld(character)
    local state = stateOf(character)
    if not state then
        return false, nil
    end
    return state.hold, state.holdAbility
end

-- The ban stops the game's shove too, so a hold lets go while the shove key is down.
local function shoving(character)
    return character.isMeleePressed ~= nil and character:isMeleePressed() == true
end

-- The per-click gate: with heavy attacks on and Continuous heavy attacks off, a heavy fires only on a fresh click.
-- While the button is held after one (clickConsumed), and no swing is playing, attacking is banned with the game's
-- own flag. Normal swings are never gated: holding the button runs through the chain, as the game's own
-- swings do. We remember whether the game had banned attacking before we did, and only clear a ban
-- we set: vanilla's timed actions and UI pages set and clear the same flag.
local function updateBan(character, state)
    state.hold, state.holdAbility = askHolds(character, state)
    local gate = (state.hold and not shoving(character)) or
        (state.heavy and not state.continuous and state.button and not state.swinging and
        state.clickConsumed and SF.heavyStyle(character) ~= nil)
    if gate then
        if not state.bannedByUs then
            state.banPrior = character:isBannedAttacking()
            state.bannedByUs = true
        end
        if not character:isBannedAttacking() then
            character:setBannedAttacking(true)
        end
    elseif state.bannedByUs then
        state.bannedByUs = false
        if not state.banPrior and character:isBannedAttacking() then
            character:setBannedAttacking(false)
        end
    end
end

-- keepAttackBan(character): puts our ban back if another mod cleared it since updateBan. The client calls it after
-- every other mod's player update (SF_AttackInput.lua), just before the game reads the ban: some mods clear it every
-- update, whoever set it (Horse, while you aren't riding).
function SF.keepAttackBan(character)
    local state = stateOf(character)
    if state and state.bannedByUs and not character:isBannedAttacking() then
        character:setBannedAttacking(true)
        return true
    end
    return false
end

-- attackInput(character, buttonDown, continuous): every player update, from the client: the attack button's
-- state and the Continuous heavy attacks option. A release arms the next click and lifts our ban.
function SF.attackInput(character, buttonDown, continuous)
    local state = stateOf(character)
    if not state then
        return
    end
    state.continuous = continuous == true
    state.button = buttonDown == true
    if not state.button then
        state.clickConsumed = false
        state.keptDown = false
    end
    updateBan(character, state)
end

-- Award the weapon's (if any) progression tracks for a swing that hit. Runs under pcall so it never breaks a hit; each
-- distinct failure is printed once.
local reportedAwardErrors = {}
local function awardHitProgression(character, weapon)
    if not weapon then
        return
    end
    local ok, err = pcall(function()
        SF._Progression.hit(character, weapon)
    end)
    if not ok then
        local key = tostring(err)
        if not reportedAwardErrors[key] then
            reportedAwardErrors[key] = true
            print("[StyleFramework] progression award failed: " .. key)
        end
    end
end

-- A settled heavy swing: its endurance and fatigue, the next heavy, and the normal chain back at its start.
local function settleHeavy(character, state, heavy)
    local stats = character:getStats()
    if (heavy.endurance or 0) > 0 then
        stats:remove(CharacterStat.ENDURANCE, heavy.endurance)
    end
    if (heavy.fatigue or 0) > 0 then
        stats:add(CharacterStat.FATIGUE, heavy.fatigue)
    end
    if heavy.combo then
        state.heavyStep = state.heavyStep % #heavy.combo + 1
    end
    state.step = 1
    state.clickConsumed = true -- this click is spent: the next heavy needs a fresh one (updateBan)
end

-- A settled swing's step: a heavy one pays and advances the heavy chain, else the normal chain advances.
local function advanceSteps(character, state, pending, attacks)
    if pending.heavy and attacks and isHeavyMove(attacks, pending.move) then
        settleHeavy(character, state, attacks.heavy)
    elseif pending.steps > 0 then
        state.step = state.step % pending.steps + 1
    end
end

local function traceSwing(state, pending)
    if SF.trace then
        print("[StyleFramework] swing source=" .. tostring(pending.source) .. " move=" .. tostring(pending.move) ..
            " heavy=" .. tostring(pending.heavy == true) .. " next step=" .. tostring(state.step))
    end
end

-- A swing the game started: what it was is settled on the next tick, once the game has set the floor and shove
-- flags (OnWeaponSwing comes just before it does).
local function settle(character, state)
    local pending = state.pending
    state.pending = nil
    if character:getVariableBoolean("AimFloorAnim") or character:isDoShove() then
        return
    end
    local style = pending.styleId and SF.getStyle(pending.styleId)
    local attacks = style and style.attacks
    local move = pending.move
    advanceSteps(character, state, pending, attacks)
    traceSwing(state, pending)
    if attacks and attacks.onSwing then
        SF._callStyle(style, "onSwing", attacks.onSwing, character, pending.slot, move, pending.weapon)
    end
end

-- attackHit(character, target, weapon): the game's OnWeaponHitCharacter. The first body a swing strikes makes it count
-- toward the weapon's tracks, however many it strikes; a swing at nothing, and a shove, don't.
function SF.attackHit(character, target, weapon)
    local state = stateOf(character)
    if not state or not state.mayCount or not target or target == character or character:isDoShove()
        or now() - state.swingStart > SWING_TIMEOUT_MS then
        return
    end
    state.mayCount = false
    awardHitProgression(character, weapon)
end

-- attackTick(character): every player update (the client calls it).
function SF.attackTick(character)
    local state = stateOf(character)
    if not state then
        return
    end
    if state.started then
        tellSwing(character, state)
    end
    if state.pending then
        settle(character, state)
    end
    if state.swinging and now() - state.swingStart > SWING_TIMEOUT_MS then
        state.swinging = false
        state.lastEnd = now()
    end
    refresh(character, state)
    updateBan(character, state)
end

-- attackSwing(character, weapon): the game's OnWeaponSwing.
function SF.attackSwing(character, weapon)
    local state = stateOf(character)
    if not state then
        return
    end
    if state.started then
        tellSwing(character, state)
    end
    if state.swinging then
        -- The last swing never reported finishing (cut short before its hit): it's over, so the chain goes on.
        if state.pending then
            settle(character, state)
        end
        state.swinging = false
        state.lastEnd = now()
        refresh(character, state)
    end
    local style, slot = SF.getAttackStyle(character)
    if state.next and state.next.heavy then
        style = SF.getStyle(state.next.style) or style -- the heavy style, whichever is attacking
    end
    local steps, source = SF.getCombo(character)
    state.swinging = true
    state.keptDown = true -- until the button is seen up (SF.attackInput)
    state.swingStart = now()
    state.mayCount = true -- until it strikes a body (SF.attackHit)
    state.started = { weapon = weapon } -- told to the swing handlers on the next tick
    if source or (state.next and state.next.heavy) then -- a heavy with no chain is counted (and costs) too
        state.pending = { styleId = style and style.id, slot = slot, move = state.move, heavy = state.heavy,
            weapon = weapon, source = source, steps = steps and #steps or 0 }
    end
end

-- attackFinished(character, weapon): the game's OnPlayerAttackFinished. The next move is set at once, so a held
-- attack button's next swing already has it.
function SF.attackFinished(character, weapon)
    local state = stateOf(character)
    if not state then
        return
    end
    if state.started then
        tellSwing(character, state)
    end
    if state.pending then
        settle(character, state)
    end
    state.swinging = false
    state.lastEnd = now()
    refresh(character, state)
    updateBan(character, state)
end

-- isHeavyMode(character): whether heavy attacks are on. For a local player, its own state; for anyone else (on the
-- server, or another client), the SFHeavy variable the relay set from that player's last state.
function SF.isHeavyMode(character)
    if SF._npcHeavy and character and SF._npcHeavy[character] then
        return true
    end
    local state = stateOf(character)
    if state then
        return state.heavy
    end
    return character ~= nil and character.getVariableBoolean ~= nil
        and character:getVariableBoolean(SF.VARIABLES.heavy) == true
end

-- setHeavyMode(character, on): heavy attacks on or off for a local player (for this session).
function SF.setHeavyMode(character, on)
    local state = stateOf(character)
    if not state then
        return
    end
    state.heavy = on == true
    if state.heavy then
        state.heavyStep = 1
        -- A button already held when heavy attacks come on has spent its click: no heavy until it is released.
        if state.button then
            state.clickConsumed = true
        end
    end
    character:setVariable(SF.VARIABLES.heavy, state.heavy)
    refresh(character, state)
    updateBan(character, state)
end

-- getNextMove(character): the move SFMove holds now ("" with no chain, or a step the game swings).
function SF.getNextMove(character)
    local state = stateOf(character)
    return state and state.move or ""
end

-- getNextStep(character): the step the next swing plays (SF.resolveMove's shape, heavy = true for a heavy move),
-- or nil with no chain. Its grip is what SF_Grip.lua holds the weapon in.
function SF.getNextStep(character)
    local state = stateOf(character)
    return state and state.next or nil
end

-- isSwinging(character): whether a counted swing is playing (between OnWeaponSwing and its end).
function SF.isSwinging(character)
    local state = stateOf(character)
    return state ~= nil and state.swinging
end

-- Forgets a local player's attack state (a new character in the same player slot).
function SF.resetAttacks(character)
    if isLocal(character) then
        states[character:getPlayerNum()] = nil
    end
end

SF.onStyleChanged(function(character)
    local state = stateOf(character)
    if state then
        refresh(character, state)
    end
end)

return SF
