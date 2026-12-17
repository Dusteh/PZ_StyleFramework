-- Masteries: one overall skill, 0 to 10, for a whole mod's abilities, as a skill of the game's own (in the Skills
-- panel, with its books, traits and experience options). Using the abilities trains it, and the mod reads from its
-- level how much stronger, wider, likelier or bigger to look everything it does should be. It's beside the progression
-- tracks and enhancements (SF_Enhancements.lua), never instead of them.
--
-- The mod adds the skill itself, in its 42/media/perks.txt (with IGUI_perks_<translation>, and
-- IGUI_perks_<id>_Description for the panel's tooltip, in IG_UI.json), and registers it here by its id:
--
--   SF.registerMastery{
--       id = "mymod_mastery", perk = "MyModMastery",
--       points = function(abilityId) return 2 end, -- or { [abilityId] = 2 }: what a use is worth; nil for none
--       xp = 10,                                   -- experience a point, or function() -> experience
--       scales = { power = function(level) return 1 + level * 0.1 end }, -- any names: the mod's own multipliers
--   }
--   SF.getMastery(id), SF.getMasteries()           the definition; every id, in order
--   SF.getMasteryPerk(id)                          the game's skill, or nil while it isn't there
--   SF.getMasteryLevel(character, id)              0 to 10; an NPC's is always 0
--   SF.masteryScale(character, id, name)           what that multiplier is at the character's level (1 with no such
--   one)
--   SF.masteryScaleAt(level, id, name)             the same at a level
--   SF.awardMastery(character, id, points)         trains it, where the world is kept; false if it did nothing
--   SF.awardAbilityMastery(character, abilityId)   every mastery the ability trains. The framework calls it with each
--                                                  use that had an effect (SF.awardAbilityProgression)
--   SF.hasMastery(id, level)                       a `known` function for a pose (SF_Poses.lua) or an ability
--
-- The game gives an unboosted skill a quarter of the experience awarded, and sends the result to the player's client.
local SF = require "StyleFramework/SF_API"

SF.MASTERY_MAX = 10

local masteries, order = {}, {}

function SF.registerMastery(def)
    local api = "StyleFramework.registerMastery"
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" or type(def.perk) ~= "string" then
        error(api .. ": expected a table with an id and the id of a skill (perk)", 2)
    end
    if masteries[def.id] then
        error(api .. ": a mastery '" .. def.id .. "' is already registered", 2)
    end
    for name, scale in pairs(def.scales or {}) do
        if type(scale) ~= "function" then
            error(api .. "(" .. def.id .. "): the scale " .. tostring(name) .. " must be a function of the level", 2)
        end
    end
    local mastery = { id = def.id, perk = def.perk, points = def.points or {}, xp = def.xp or 1,
        scales = def.scales or {} }
    masteries[def.id] = mastery
    order[#order + 1] = def.id
    return mastery
end

function SF.getMastery(id)
    return masteries[id]
end

function SF.getMasteries()
    local out = {}
    for i, id in ipairs(order) do
        out[i] = id
    end
    return out
end

function SF.getMasteryPerk(id)
    local mastery = masteries[id]
    return mastery and Perks and Perks[mastery.perk] or nil
end

function SF.getMasteryDisplayName(id)
    local mastery = masteries[id]
    if not mastery then return "" end
    local key = "IGUI_perks_" .. mastery.perk
    if type(getTextOrNull) == "function" then
        local txt = getTextOrNull(key)
        if txt and txt ~= "" then return txt end
    end
    return mastery.perk
end

function SF.masteryForAbility(abilityId)
    if not abilityId then return nil end
    for _, id in ipairs(order) do
        local points = masteries[id].points
        local worth
        if type(points) == "function" then
            local ok, v = pcall(points, abilityId)
            worth = ok and v or nil
        else
            worth = points[abilityId]
        end
        if worth then
            return id
        end
    end
    return nil
end

function SF.getRawMasteryLevel(character, id)
    local perk = SF.getMasteryPerk(id)
    if not perk or not character or not character.getPerkLevel or (SF.isNpc and SF.isNpc(character)) then
        return 0
    end
    return math.max(0, math.min(SF.MASTERY_MAX, tonumber(character:getPerkLevel(perk)) or 0))
end

local function masteryPowerTable(character, create)
    if not character or not character.getModData then return nil end
    local md = character:getModData()
    if not md then return nil end
    local root = md.StyleFramework
    if not root then
        if not create then return nil end
        root = {}
        md.StyleFramework = root
    end
    if not root.masteryPower then
        if not create then return nil end
        root.masteryPower = {}
    end
    return root.masteryPower
end

-- Returns (effectiveLevel, rawLevel) for mastery `id`. Effective level is capped to rawLevel (and to the
-- player's chosen 0..10 slider setting if dialed down).
function SF.getMasteryPowerLevel(character, id)
    local raw = SF.getRawMasteryLevel(character, id)
    local tbl = masteryPowerTable(character, false)
    local cap = tbl and tonumber(tbl[id]) or nil
    if cap == nil then
        return raw, raw
    end
    return math.max(0, math.min(raw, math.floor(cap + 0.5))), raw
end

function SF.setMasteryPowerLevel(character, id, level)
    local raw = SF.getRawMasteryLevel(character, id)
    local tbl = masteryPowerTable(character, true)
    if not tbl then return raw, raw end
    if level == nil then
        tbl[id] = nil
        return raw, raw
    end
    local clamped = math.max(0, math.min(raw, math.floor((tonumber(level) or 0) + 0.5)))
    -- Setting at or above the current skill level clears the cap so future level-ups track automatically.
    if clamped >= raw then
        tbl[id] = nil
        return raw, raw
    end
    tbl[id] = clamped
    return clamped, raw
end

function SF.getMasteryLevel(character, id)
    local eff = SF.getMasteryPowerLevel(character, id)
    return eff
end

function SF.masteryScaleAt(level, id, name)
    local scale = masteries[id] and masteries[id].scales[name]
    return scale and tonumber(scale(level)) or 1
end

function SF.masteryScale(character, id, name)
    return SF.masteryScaleAt(SF.getMasteryLevel(character, id), id, name)
end

function SF.hasMastery(id, level)
    return function(character)
        return SF.getRawMasteryLevel(character, id) >= level
    end
end

function SF.awardMastery(character, id, points)
    local mastery, perk = masteries[id], SF.getMasteryPerk(id)
    if not perk or not character or isClient() or not instanceof(character, "IsoPlayer")
            or (SF.isNpc and SF.isNpc(character)) then
        return false
    end
    local rate = type(mastery.xp) == "function" and mastery.xp() or mastery.xp
    local amount = (tonumber(points) or 0) * (tonumber(rate) or 0)
    if SF.getBoonStat then -- a boon's "xp:<mastery id>" stat, in percent (SF_Rituals.lua): +100 doubles it
        amount = amount * math.max(0, 1 + SF.getBoonStat(character, "xp:" .. id) / 100)
    end
    if amount <= 0 then
        return false
    end
    addXp(character, perk, amount)
    if SF.trace then
        print("[StyleFramework] mastery_xp id=" .. id .. " amount=" .. tostring(amount) .. " level="
            .. tostring(SF.getMasteryLevel(character, id)))
    end
    return true
end

function SF.awardAbilityMastery(character, abilityId)
    for _, id in ipairs(order) do
        local points = masteries[id].points
        local worth
        if type(points) == "function" then
            worth = points(abilityId)
        else
            worth = points[abilityId]
        end
        if worth then
            SF.awardMastery(character, id, worth)
        end
    end
end

return SF
