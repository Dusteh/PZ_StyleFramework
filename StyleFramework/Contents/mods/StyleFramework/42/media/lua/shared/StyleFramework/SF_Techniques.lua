-- Techniques: abilities that play a chain of moves from the move library, their effect landing on the moves' hits.
-- A technique is a slot ability registered with `moves` (its default combo) and optional `onHit`. Using it starts a
-- run: while it lasts the player's swings go through the technique's chain (SF.getCombo prefers it), each swing
-- spends one step, and each hit runs onHit on the world's side (the "sf:tech:<id>" effect). A press plays one cycle;
-- a channelled technique (SF.registerChannel) keeps the run up while the key is held, its clientTick refreshing the
-- window, until the channel ends (stamina, time, walking, release).
--
-- What it plays is its registered moves. Players don't pick it: the attack chain is the one chain they build, and a
-- mod whose ability is an attack reads that (SF.getChain), as Awakened's casts do.
--
--   SF.registerAbility{ id = "mymod_flame", moves = { "sf.1h_side", "sf.2h_overhead" },
--       onHit = function(caster, target, point, data) end,   -- the world's side, per hit of a technique swing
--       ... as any ability (cost, cooldown, learn/known); aim/range optional (default: the caster, 2 tiles) }
--   SF.registerChannel("mymod_flame", { ... })               -- optional: hold the key to keep firing steps
--
--   SF.getTechniqueChain(character, id)                      -- a copy of its moves
--   SF.isTechnique(idOrAbility), SF.activeTechnique(character)
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Moves"
require "StyleFramework/SF_Abilities"

local Techniques = {}
SF._Techniques = Techniques

Techniques.WINDOW = 1.0     -- seconds of no swing before a run lapses
Techniques.EFFECT_PREFIX = "sf:tech:"

local active = {}           -- playerNum -> { id, steps, swingsLeft, endsAt, channel }

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

function SF.isTechnique(ability)
    if type(ability) == "string" then
        ability = SF.getAbility(ability)
    end
    return ability ~= nil and ability.technique == true
end

-- The chain a technique plays: its registered moves.
function SF.getTechniqueChain(_, id)
    local ability = SF.getAbility(id)
    if not ability or not ability.technique then
        return nil
    end
    local copy = {}
    for i, ref in ipairs(ability.moves or {}) do
        copy[i] = ref
    end
    return copy
end

-- Deprecated: the Styles page had a picker for each ability's moves, which conflicted with the attack chain. It does
-- nothing now, and picks saved with it are ignored.
function SF.setTechniqueChain()
    return false
end

local function stepsOf(chain)
    local steps = {}
    for _, ref in ipairs(chain) do
        local step = SF.resolveMove(ref)
        if not step then
            return nil
        end
        steps[#steps + 1] = step
    end
    return steps
end

-- start(character, id): begins a run of the technique (one cycle, or kept up by its channel).
function Techniques.start(character, id)
    if not isLocal(character) then
        return false
    end
    local chain = SF.getTechniqueChain(character, id)
    local steps = chain and stepsOf(chain)
    if not steps or #steps == 0 then
        return false
    end
    active[character:getPlayerNum()] = {
        id = id, steps = steps, swingsLeft = #steps,
        endsAt = getTimestampMs() + Techniques.WINDOW * 1000,
        channel = SF.isChanneling and SF.isChanneling(character, id) or false,
    }
    return true
end

function Techniques.stop(character, id)
    if not isLocal(character) then
        return
    end
    local run = active[character:getPlayerNum()]
    if run and (id == nil or run.id == id) then
        active[character:getPlayerNum()] = nil
    end
end

function SF.activeTechnique(character)
    if not isLocal(character) then
        return nil
    end
    local run = active[character:getPlayerNum()]
    return run and run.id or nil
end

-- The combo override SF.getCombo consults: the running technique's steps, while it lasts.
function Techniques.combo(character)
    if not isLocal(character) then
        return nil
    end
    local run = active[character:getPlayerNum()]
    if not run then
        return nil
    end
    local now = getTimestampMs()
    if run.channel and SF.isChanneling and SF.isChanneling(character, run.id) then
        run.endsAt = now + Techniques.WINDOW * 1000   -- held: the window keeps refreshing
    elseif now > run.endsAt or run.swingsLeft <= 0 then
        active[character:getPlayerNum()] = nil
        return nil
    end
    return run.steps, "technique:" .. run.id
end

-- A counted swing spends one step of the run.
function Techniques.onSwing(character)
    if not isLocal(character) then
        return
    end
    local run = active[character:getPlayerNum()]
    if not run then
        return
    end
    run.swingsLeft = run.swingsLeft - 1
    run.endsAt = getTimestampMs() + Techniques.WINDOW * 1000
    if run.swingsLeft <= 0 and not run.channel then
        active[character:getPlayerNum()] = nil
    end
end

-- A hit during a run lands the technique's onHit on the world's side.
function Techniques.onHit(character, target, weapon, damage)
    if not isLocal(character) or not target then
        return
    end
    local run = active[character:getPlayerNum()]
    if not run then
        return
    end
    SF.runEffect(character, Techniques.EFFECT_PREFIX .. run.id, target, { damage = damage })
end

-- A channelled technique's run ends with its channel; a held key keeps it up (the input polls the key).
function Techniques.tick(now)
    for num, run in pairs(active) do
        local character = getSpecificPlayer and getSpecificPlayer(num)
        if run.channel then
            if not (SF.isChanneling and SF.isChanneling(character, run.id)) then
                active[num] = nil
            end
        elseif now > run.endsAt then
            active[num] = nil
        end
    end
end

if Events and Events.OnTick then
    Events.OnTick.Add(function()
        Techniques.tick(getTimestampMs())
    end)
end

if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(_, character)
        if isLocal(character) then
            active[character:getPlayerNum()] = nil
        end
    end)
end

return SF
