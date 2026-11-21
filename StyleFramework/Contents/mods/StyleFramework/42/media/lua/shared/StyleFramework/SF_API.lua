-- Style Framework's public API. Other mods build on what's here: keep it backward compatible once released.
--
--   local SF = require "StyleFramework/SF_API"
--
-- A style is registered once, when its mod's Lua loads:
--
--   SF.registerStyle{
--       id = "mymod_staff",            -- unique; prefix it with your mod's
--       name = "UI_MyMod_Style_Staff", -- translation key (or plain text)
--       group = "UI_MyMod_Group",      -- heading in the style window
--       match = { primary = { categories = { "base:long_blade" } }, twoHanded = true }, -- see SF_Match.lua
--       matches = function(character, loadout) return true end, -- optional; with match, both must hold
--       priority = 0,                  -- the default pick among fitting styles; higher wins
--       known = function(character) return true end, -- optional; false keeps the style out (learning, mastery)
--       onActivate = function(character, loadout) end,
--       onDeactivate = function(character) end,
--   }
--
-- Fields the framework doesn't know yet (actions, resources, learn, ...) are kept on the style untouched.
--
-- Selection: for each local player, whenever the loadout changes, the styles that are registered, known, enabled
-- and fit the loadout are the candidates. The player's most recent choice among them wins (SF.choose); with none,
-- the highest priority, then the earliest registered. With no candidate, no style is active and the game's own
-- combat runs.
--
-- Animation variables the framework owns (styles' AnimSets read them; only the framework sets them):
--   SFActive   true while any style is active
--   SFStyle    the active style's id, "" with none
-- Reserved for the actions layer, false until then: SFMove (""), SFHolding, SFBlocking, SFCasting.
--
-- Player choices persist in the player's modData under "StyleFramework".
local Loadout = require "StyleFramework/SF_Loadout"
local Match = require "StyleFramework/SF_Match"

local SF = StyleFramework or {}
StyleFramework = SF

SF.VERSION = 1
SF.trace = SF.trace or false

local styles = {}       -- id -> style
local order = {}        -- ids, in registration order
local listeners = {}    -- onStyleChanged functions
local players = {}      -- playerNum -> { active = id or nil, signature = string, dirty = bool }

local MODDATA = "StyleFramework"
local RECENT_LIMIT = 32
SF.VARIABLES = { active = "SFActive", style = "SFStyle" }
SF.RESERVED_VARIABLES = { move = "SFMove", holding = "SFHolding", blocking = "SFBlocking", casting = "SFCasting" }

local function trace(message)
    if SF.trace then
        print("[StyleFramework] " .. message)
    end
end

-- Calls a function another mod gave us. Its failure is reported once per style and phase and treated as "no",
-- so one broken style can't stop the others.
local reported = {}
local function call(style, phase, fn, ...)
    local ok, result = pcall(fn, ...)
    if not ok then
        local key = style.id .. ":" .. phase
        if not reported[key] then
            reported[key] = true
            print("[StyleFramework] style " .. style.id .. ": " .. phase .. " failed: " .. tostring(result))
        end
        return nil
    end
    return result
end

-- Registry ----------------------------------------------------------------------------------------------------

function SF.registerStyle(definition)
    if type(definition) ~= "table" then
        error("StyleFramework.registerStyle: expected a table", 2)
    end
    local id = definition.id
    if type(id) ~= "string" or id == "" then
        error("StyleFramework.registerStyle: id must be a non-empty string", 2)
    end
    if styles[id] then
        error("StyleFramework.registerStyle: a style '" .. id .. "' is already registered", 2)
    end
    if definition.match == nil and definition.matches == nil then
        error("StyleFramework.registerStyle(" .. id .. "): needs match, matches, or both", 2)
    end
    for _, field in ipairs({ "matches", "known", "onActivate", "onDeactivate" }) do
        if definition[field] ~= nil and type(definition[field]) ~= "function" then
            error("StyleFramework.registerStyle(" .. id .. "): " .. field .. " must be a function", 2)
        end
    end
    if definition.priority ~= nil and type(definition.priority) ~= "number" then
        error("StyleFramework.registerStyle(" .. id .. "): priority must be a number", 2)
    end
    local compiled
    if definition.match ~= nil then
        local problem
        compiled, problem = Match.compile(definition.match)
        if not compiled then
            error("StyleFramework.registerStyle(" .. id .. "): " .. problem, 2)
        end
    end
    local style = {}
    for key, value in pairs(definition) do
        style[key] = value
    end
    style.name = style.name or id
    style.priority = style.priority or 0
    style.index = #order + 1
    style.compiledMatch = compiled
    styles[id] = style
    order[#order + 1] = id
    -- A style registered after players exist (a mod loading late) gets a chance at them.
    for _, state in pairs(players) do
        state.dirty = true
    end
    trace("registered " .. id)
    return style
end

function SF.getStyle(id)
    return styles[id]
end

-- All styles, in registration order.
function SF.getStyles()
    local list = {}
    for i, id in ipairs(order) do
        list[i] = styles[id]
    end
    return list
end

-- Player choices (modData) ------------------------------------------------------------------------------------

local function choices(character)
    local data = character:getModData()
    local mine = data[MODDATA]
    if type(mine) ~= "table" then
        mine = {}
        data[MODDATA] = mine
    end
    mine.version = mine.version or 1
    if type(mine.recent) ~= "table" then
        mine.recent = {}
    end
    if type(mine.disabled) ~= "table" then
        mine.disabled = {}
    end
    return mine
end

function SF.isEnabled(character, id)
    return choices(character).disabled[id] ~= true
end

function SF.setEnabled(character, id, enabled)
    choices(character).disabled[id] = (enabled == false) or nil
    SF.refresh(character)
end

-- choose: makes id the player's pick whenever it fits. Ids of styles not loaded right now are kept, so removing a
-- mod for a while doesn't lose the choice.
function SF.choose(character, id)
    if not styles[id] then
        error("StyleFramework.choose: no style '" .. tostring(id) .. "'", 2)
    end
    local recent = choices(character).recent
    for i = #recent, 1, -1 do
        if recent[i] == id then
            table.remove(recent, i)
        end
    end
    table.insert(recent, 1, id)
    while #recent > RECENT_LIMIT do
        table.remove(recent)
    end
    SF.refresh(character)
end

-- Selection ---------------------------------------------------------------------------------------------------

local function fits(style, character, loadout)
    if style.known and not call(style, "known", style.known, character) then
        return false
    end
    if style.compiledMatch and not call(style, "match", style.compiledMatch, character, loadout) then
        return false
    end
    if style.matches and not call(style, "matches", style.matches, character, loadout) then
        return false
    end
    return true
end

-- getCandidates: the styles that could be active with this loadout (all enabled, known and fitting ones), best
-- first by priority then registration. The selector's pick is SF.pick.
function SF.getCandidates(character, loadout)
    loadout = loadout or Loadout.take(character)
    local mine = choices(character)
    local list = {}
    for _, id in ipairs(order) do
        local style = styles[id]
        if not mine.disabled[id] and fits(style, character, loadout) then
            list[#list + 1] = style
        end
    end
    table.sort(list, function(a, b)
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        return a.index < b.index
    end)
    return list
end

function SF.pick(character, loadout)
    local candidates = SF.getCandidates(character, loadout)
    if #candidates == 0 then
        return nil
    end
    local byId = {}
    for _, style in ipairs(candidates) do
        byId[style.id] = style
    end
    for _, id in ipairs(choices(character).recent) do
        if byId[id] then
            return byId[id]
        end
    end
    return candidates[1]
end

function SF.getLoadout(character)
    return Loadout.take(character)
end

-- Only local players have a selector for now; anything else (zombies, NPCs, remote players) gets no style.
local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

local function stateOf(character)
    if not isLocal(character) then
        return nil
    end
    local num = character:getPlayerNum()
    local state = players[num]
    if not state then
        state = { dirty = true }
        players[num] = state
    end
    return state
end

-- The active style of a local player, or nil. Other players' styles come with the multiplayer relay (later).
function SF.getActiveStyle(character)
    local state = isLocal(character) and players[character:getPlayerNum()]
    return state and state.active and styles[state.active] or nil
end

function SF.onStyleChanged(fn)
    if type(fn) ~= "function" then
        error("StyleFramework.onStyleChanged: expected a function", 2)
    end
    listeners[#listeners + 1] = fn
end

local function setVariables(character, style)
    character:setVariable(SF.VARIABLES.active, style ~= nil)
    character:setVariable(SF.VARIABLES.style, style and style.id or "")
end

-- Switches the active style: the old one's onDeactivate, the variables, the new one's onActivate, then listeners.
local function activate(character, state, style, loadout)
    local old = state.active and styles[state.active] or nil
    if old == style then
        return
    end
    if old and old.onDeactivate then
        call(old, "onDeactivate", old.onDeactivate, character)
    end
    state.active = style and style.id or nil
    setVariables(character, style)
    if style and style.onActivate then
        call(style, "onActivate", style.onActivate, character, loadout)
    end
    trace("player " .. character:getPlayerNum() .. ": " .. (old and old.id or "none") .. " -> " ..
        (style and style.id or "none"))
    for _, fn in ipairs(listeners) do
        local ok, problem = pcall(fn, character, style, old, loadout)
        if not ok then
            print("[StyleFramework] an onStyleChanged listener failed: " .. tostring(problem))
        end
    end
end

-- update: re-resolves a local player's style if the loadout changed (or something marked it dirty). Called by the
-- client's per-player update; `force` re-resolves regardless.
function SF.update(character, force)
    local state = stateOf(character)
    if not state then
        return
    end
    local loadout = Loadout.take(character)
    if not force and not state.dirty and loadout.signature == state.signature then
        return
    end
    state.signature = loadout.signature
    state.dirty = false
    activate(character, state, SF.pick(character, loadout), loadout)
end

-- refresh: re-resolve now (after a choice, an enable/disable, or a change a style's `known` depends on).
function SF.refresh(character)
    SF.update(character, true)
end

-- reset: forgets a local player's active style without calling onDeactivate (the character is gone: death, a new
-- character in the same slot).
function SF.reset(character)
    if isLocal(character) then
        players[character:getPlayerNum()] = nil
    end
end

-- Marks a local player for re-resolving on their next update (an equip event, say).
function SF.markDirty(character)
    local state = stateOf(character)
    if state then
        state.dirty = true
    end
end

-- Initial values for the variables, so AnimSet conditions never read an unset one.
function SF.initVariables(character)
    setVariables(character, nil)
    character:setVariable(SF.RESERVED_VARIABLES.move, "")
    character:setVariable(SF.RESERVED_VARIABLES.holding, false)
    character:setVariable(SF.RESERVED_VARIABLES.blocking, false)
    character:setVariable(SF.RESERVED_VARIABLES.casting, false)
end

return SF
