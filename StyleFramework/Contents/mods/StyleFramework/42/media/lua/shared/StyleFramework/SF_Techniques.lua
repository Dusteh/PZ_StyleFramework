-- Techniques: abilities that play a chain of moves from the move library, their effect landing on the moves' hits.
-- A technique is a slot ability registered with `moves` (its default combo) and optional `onHit`. Using it starts a
-- run: while it lasts the player's swings go through the technique's chain (SF.getCombo prefers it), each swing
-- spends one step, and each hit runs onHit on the world's side (the "sf:tech:<id>" effect). A press plays one cycle;
-- a channelled technique (SF.registerChannel) keeps the run up while the key is held, its clientTick refreshing the
-- window, until the channel ends (stamina, time, walking, release).
--
-- The chain is the player's own per technique (modData SFAbilities.techniques[id]), edited from the Styles page's
-- SF HK chain button (the chain editor's "technique" mode); without a pick it is the ability's registered moves.
--
--   SF.registerAbility{ id = "mymod_flame", moves = { "sf.1h_side", "sf.2h_overhead" },
--       onHit = function(caster, target, point, data) end,   -- the world's side, per hit of a technique swing
--       ... as any ability (cost, cooldown, learn/known); aim/range optional (default: the caster, 2 tiles) }
--   SF.registerChannel("mymod_flame", { ... })               -- optional: hold the key to keep firing steps
--
--   SF.getTechniqueChain(character, id), SF.setTechniqueChain(character, id, chain)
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

local function techData(character)
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    md.SFAbilities.techniques = md.SFAbilities.techniques or {}
    return md.SFAbilities.techniques
end

-- The chain a technique plays: the player's pick for it, else its registered moves.
function SF.getTechniqueChain(character, id)
    local ability = SF.getAbility(id)
    if not ability or not ability.technique then
        return nil
    end
    local mine = techData(character)[id]
    local refs = type(mine) == "table" and mine or ability.moves
    local copy = {}
    for i, ref in ipairs(refs or {}) do
        copy[i] = ref
    end
    return copy
end

function SF.setTechniqueChain(character, id, chain)
    local ability = SF.getAbility(id)
    if not ability or not ability.technique then
        return false
    end
    if chain == nil then
        techData(character)[id] = nil
        return true
    end
    if type(chain) ~= "table" or #chain < 1 or #chain > SF.maxChainLength() then
        return false
    end
    for _, ref in ipairs(chain) do
        if not SF.resolveMove(ref) then
            return false
        end
    end
    local copy = {}
    for i, ref in ipairs(chain) do
        copy[i] = ref
    end
    techData(character)[id] = copy
    return true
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
