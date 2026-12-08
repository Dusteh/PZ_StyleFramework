-- Style Framework: validation of style definitions for the registry (SF_API.lua).
--
--   local Validate = require "StyleFramework/SF_StyleValidate"
--
-- Every check returns nil, or a message naming what's wrong; SF_API.lua raises it. Loading this file defines no
-- globals and has no side effects.

local Validate = {}

Validate.SLOT_SET = { primary = true, secondary = true, both = true }

local MOVE_PATTERN = "^[%w_]+$"
local REGISTER = "StyleFramework.registerStyle"
local FUNCTION_FIELDS = { "matches", "known", "onActivate", "onDeactivate" }
local ATTACK_FIELDS = { combo = true, window = true, heavy = true, onSwing = true, customChain = true, clips = true }
local HEAVY_FIELDS = { move = true, combo = true, endurance = true, fatigue = true }
local CLIPS_MESSAGE = "attacks.clips must be a table of move name = clip name"

local function isMoveName(move)
    return type(move) == "string" and move:find(MOVE_PATTERN) ~= nil
end

-- Validation of an acceptance list.
function Validate.checkItems(items)
    if type(items) ~= "table" or #items == 0 then
        return "items must be a non-empty list of full types (\"Base.Katana\") or \"empty\""
    end
    for i, key in ipairs(items) do
        if type(key) ~= "string" or (key ~= "empty" and not key:find("^[^%.%s]+%.[^%.%s]+$")) then
            return "items[" .. i .. "] must be a full type (\"Module.Type\") or \"empty\", not " .. tostring(key)
        end
    end
    return nil
end

-- A non-empty list of move names, named `name` in messages (attacks.combo, attacks.heavy.combo).
local function checkMoveList(list, name)
    if type(list) ~= "table" or #list == 0 then
        return name .. " must be a non-empty list of move names"
    end
    for i, move in ipairs(list) do
        if not isMoveName(move) then
            return name .. "[" .. i .. "] must be a move name (letters, digits, _)"
        end
    end
    return nil
end

local function checkAttackFields(attacks)
    for field in pairs(attacks) do
        if not ATTACK_FIELDS[field] then
            return "attacks has an unknown field '" .. tostring(field) .. "'"
        end
    end
    return nil
end

local function checkClips(clips)
    if clips == nil then
        return nil
    end
    if type(clips) ~= "table" then
        return CLIPS_MESSAGE
    end
    for move, clip in pairs(clips) do
        if type(move) ~= "string" or type(clip) ~= "string" or clip == "" then
            return CLIPS_MESSAGE
        end
    end
    return nil
end

local function checkHeavyMove(heavy)
    local hasMove, hasCombo = heavy.move ~= nil, heavy.combo ~= nil
    if hasMove == hasCombo then
        return "attacks.heavy needs exactly one of move (a name) or combo (a list of names)"
    end
    if hasMove and not isMoveName(heavy.move) then
        return "attacks.heavy.move must be a move name (letters, digits, _)"
    end
    if hasCombo then
        return checkMoveList(heavy.combo, "attacks.heavy.combo")
    end
    return nil
end

local function checkHeavyFields(heavy)
    for field, value in pairs(heavy) do
        if not HEAVY_FIELDS[field] then
            return "attacks.heavy has an unknown field '" .. tostring(field) .. "'"
        end
        if (field == "endurance" or field == "fatigue") and
            (type(value) ~= "number" or value < 0 or value > 1) then
            return "attacks.heavy." .. field .. " must be a number from 0 to 1"
        end
    end
    return nil
end

local function checkHeavy(heavy)
    if heavy == nil then
        return nil
    end
    if type(heavy) ~= "table" then
        return "attacks.heavy must be { move = name } or { combo = { names } }, with endurance and fatigue"
    end
    return checkHeavyMove(heavy) or checkHeavyFields(heavy)
end

-- Checks on an attacks table, in order, after its shape and slot.
local function checkAttackValues(attacks)
    if attacks.customChain ~= nil and type(attacks.customChain) ~= "boolean" then
        return "attacks.customChain must be true or false"
    end
    local problem = checkClips(attacks.clips) or checkMoveList(attacks.combo, "attacks.combo")
    if problem then
        return problem
    end
    if attacks.window ~= nil and (type(attacks.window) ~= "number" or attacks.window < 0) then
        return "attacks.window must be a number of seconds"
    end
    if attacks.onSwing ~= nil and type(attacks.onSwing) ~= "function" then
        return "attacks.onSwing must be a function"
    end
    return checkHeavy(attacks.heavy)
end

-- Validation of a style's attacks.
function Validate.checkAttacks(attacks, slot)
    if attacks == nil then
        return nil
    end
    if type(attacks) ~= "table" then
        return "attacks must be a table"
    end
    if slot == "secondary" then
        return "attacks are for the attacking hand: slot \"primary\" or \"both\""
    end
    return checkAttackFields(attacks) or checkAttackValues(attacks)
end

-- The definition's shape and id (full message, or nil).
local function checkIdentity(definition, styles)
    if type(definition) ~= "table" then
        return REGISTER .. ": expected a table"
    end
    local id = definition.id
    if type(id) ~= "string" or id == "" then
        return REGISTER .. ": id must be a non-empty string"
    end
    if styles[id] then
        return REGISTER .. ": a style '" .. id .. "' is already registered"
    end
    return nil
end

-- The definition's fields, before items and attacks (message without the prefix, or nil).
local function checkFields(definition)
    if not Validate.SLOT_SET[definition.slot] then
        return "slot must be \"primary\", \"secondary\" or \"both\""
    end
    for _, field in ipairs(FUNCTION_FIELDS) do
        if definition[field] ~= nil and type(definition[field]) ~= "function" then
            return field .. " must be a function"
        end
    end
    if definition.priority ~= nil and type(definition.priority) ~= "number" then
        return "priority must be a number"
    end
    if definition.item ~= nil then
        return "`item` is replaced by `items`, a list of full types (or \"empty\")"
    end
    return Validate.checkItems(definition.items) or Validate.checkAttacks(definition.attacks, definition.slot)
end

-- checkDefinition(definition, styles): nil, or the full registerStyle error message. styles: id -> style, the
-- registered styles (for duplicate ids). The match clause is compiled (and checked) by the caller.
function Validate.checkDefinition(definition, styles)
    local problem = checkIdentity(definition, styles)
    if problem then
        return problem
    end
    problem = checkFields(definition)
    if problem then
        return REGISTER .. "(" .. definition.id .. "): " .. problem
    end
    return nil
end

return Validate
