-- Attacks: a style's combo chain and heavy attack on top of the game's own melee attack.
--
-- The game still does the attack (aim, click, hit, damage, reach, hit reactions). The framework only keeps SFMove
-- set to the move the attacking hand's style plays on the next swing, and the style's AnimSet nodes pick their clip
-- by it (SFMove plus the slot's style variable). So:
--   - each counted swing advances the chain: combo[1], combo[2], ... then back to combo[1]. Holding the attack
--     button keeps swinging, so it runs through the chain too. The chain starts over when the player stops aiming,
--     or doesn't swing again within `window` seconds of the last swing ending;
--   - with heavy attacks on (SF.setHeavyMode; the client toggles it with the Heavy attacks key, Caps Lock by
--     default), every swing is the style's heavy move, costs its endurance and fatigue, and restarts the chain;
--   - a floor attack or a shove is the game's own: it isn't counted, and costs nothing. (The style's nodes need
--     AimFloorAnim false, as the game's own swing nodes do, so the game's floor animations play.)
-- SFMove only changes between swings, never during one, so a playing swing keeps its node.
--
-- The attacking hand is both hands when that slot is live, else the main hand: the off hand doesn't attack.
local SF = require "StyleFramework/SF_API"

local DEFAULT_WINDOW = 1.0
local SWING_TIMEOUT_MS = 5000 -- a swing that never reports finishing (interrupted) stops counting as one

local states = {} -- playerNum -> { step, heavy, move, swinging, swingStart, lastEnd, pending, styleId }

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
        state = { step = 1, heavy = false, move = "", swinging = false, swingStart = 0, lastEnd = 0 }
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

local function nextMove(state, style)
    local attacks = style.attacks
    if state.heavy and attacks.heavy then
        return attacks.heavy.move
    end
    local step = state.step
    if step > #attacks.combo then
        step = 1
        state.step = 1
    end
    return attacks.combo[step]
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
    if not style then
        state.step = 1
        state.styleId = nil
        setMove(character, state, "")
        return
    end
    if state.styleId ~= style.id then
        state.styleId = style.id
        state.step = 1
    end
    local window = (style.attacks.window or DEFAULT_WINDOW) * 1000
    if not character:isAiming() or (state.lastEnd > 0 and now() - state.lastEnd > window) then
        state.step = 1
    end
    setMove(character, state, nextMove(state, style))
end

-- A swing the game started: what it was is settled on the next tick, once the game has set the floor and shove
-- flags (OnWeaponSwing comes just before it does).
local function settle(character, state)
    local pending = state.pending
    state.pending = nil
    local style = SF.getStyle(pending.styleId)
    if not style or not style.attacks then
        return
    end
    if character:getVariableBoolean("AimFloorAnim") or character:isDoShove() then
        return
    end
    local attacks = style.attacks
    local move = pending.move
    if attacks.heavy and move == attacks.heavy.move and pending.heavy then
        local stats = character:getStats()
        if (attacks.heavy.endurance or 0) > 0 then
            stats:remove(CharacterStat.ENDURANCE, attacks.heavy.endurance)
        end
        if (attacks.heavy.fatigue or 0) > 0 then
            stats:add(CharacterStat.FATIGUE, attacks.heavy.fatigue)
        end
        state.step = 1
    else
        state.step = state.step % #attacks.combo + 1
    end
    if attacks.onSwing then
        SF._callStyle(style, "onSwing", attacks.onSwing, character, pending.slot, move, pending.weapon)
    end
end

-- attackTick(character): every player update (the client calls it).
function SF.attackTick(character)
    local state = stateOf(character)
    if not state then
        return
    end
    if state.pending then
        settle(character, state)
    end
    if state.swinging and now() - state.swingStart > SWING_TIMEOUT_MS then
        state.swinging = false
        state.lastEnd = now()
    end
    refresh(character, state)
end

-- attackSwing(character, weapon): the game's OnWeaponSwing.
function SF.attackSwing(character, weapon)
    local state = stateOf(character)
    if not state then
        return
    end
    local style, slot = SF.getAttackStyle(character)
    state.swinging = true
    state.swingStart = now()
    if style then
        state.pending = { styleId = style.id, slot = slot, move = state.move, heavy = state.heavy, weapon = weapon }
    end
end

-- attackFinished(character, weapon): the game's OnPlayerAttackFinished. The next move is set at once, so a held
-- attack button's next swing already has it.
function SF.attackFinished(character, weapon)
    local state = stateOf(character)
    if not state then
        return
    end
    if state.pending then
        settle(character, state)
    end
    state.swinging = false
    state.lastEnd = now()
    refresh(character, state)
end

-- isHeavyMode(character): whether heavy attacks are on. For a local player, its own state; for anyone else (on the
-- server, or another client), the SFHeavy variable the relay set from that player's last state.
function SF.isHeavyMode(character)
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
    character:setVariable(SF.VARIABLES.heavy, state.heavy)
    refresh(character, state)
end

-- getNextMove(character): the move SFMove holds now ("" with no attacking style).
function SF.getNextMove(character)
    local state = stateOf(character)
    return state and state.move or ""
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
