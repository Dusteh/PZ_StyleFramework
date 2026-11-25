-- Moves and chains of the player's own.
--
--   local SF = require "StyleFramework/SF_Moves"
--
-- The move library: moves any style's chain may use, each a complete swing (a clip with its own hit point). A
-- move's AnimSet node needs only SFMove (the move's id) and AimFloorAnim false, so it plays under whichever style
-- names it. Style Framework registers the game's own swings (SF_MoveLibrary.lua, by tools/gen_move_library.py);
-- other mods add their own moves the same way, shipping their nodes with them:
--
--   SF.registerMove{
--       id = "mymod.spin_cut",          -- unique, prefixed with your mod's and a dot ("sf." is the framework's);
--                                       -- letters, digits, _ . - (at most 64): the relay's id shape. A style's own
--                                       -- move names have no dot, so a library id never collides with one
--       name = "UI_MyMod_Move_SpinCut", -- translation key (or plain text)
--       group = "UI_MyMod_MoveGroup",   -- optional: the heading the picker lists it under
--       description = "...",            -- optional
--       clip = "MyMod_SpinCut",         -- optional: the clip its node plays, for the chain editor's preview
--   }
--
-- Chains: a player may build a chain of their own for any style with attacks (unless its attacks say
-- customChain = false): SF.CHAIN_LENGTH (4) moves, each from the library or the style's own combo. While it's set,
-- the style's swings go through it instead of attacks.combo; the heavy attack is the style's own. Chains are per
-- player and style, kept in the player's modData with their picks. A chain naming a move that isn't loaded now (a
-- mod removed) is kept but not used: the style's own combo plays until the move is back.
--
--   SF.setChain(character, styleId, { "sf.2h_side", "sf.2h_overhead", "cut1", "sf.2h_uppercut_power" })
--   SF.setChain(character, styleId, nil)     -- back to the style's own combo
--   SF.getChain(character, styleId)          -- the chain set (a copy), or nil
--   SF.getCombo(character, style)            -- the moves the style's swings go through for this player now
--   SF.canCustomizeChain(styleId)            -- whether players may build a chain for the style
--   SF.chainMoves(styleId)                   -- what a chain for the style may use: the library, then its own
--
-- Nothing new goes over the network: the move each swing plays is already relayed (SFMove), and every client has
-- the library's nodes.
local SF = require "StyleFramework/SF_API"

SF.CHAIN_LENGTH = 4

local ID_PATTERN = "^[%w_%.%-]+$"
local moves = {}     -- id -> move
local moveOrder = {}

function SF.registerMove(definition)
    if type(definition) ~= "table" then
        error("StyleFramework.registerMove: expected a table", 2)
    end
    local id = definition.id
    if type(id) ~= "string" or not id:find(ID_PATTERN) or not id:find(".", 1, true) or #id > 64 then
        error("StyleFramework.registerMove: id must be prefixed with a mod's name and a dot (\"mymod.cut\"): " ..
            "letters, digits, _ . - (at most 64)", 2)
    end
    if moves[id] then
        error("StyleFramework.registerMove: a move '" .. id .. "' is already registered", 2)
    end
    local move = {}
    for key, value in pairs(definition) do
        move[key] = value
    end
    move.name = move.name or id
    move.index = #moveOrder + 1
    moves[id] = move
    moveOrder[#moveOrder + 1] = id
    return move
end

function SF.getMove(id)
    return moves[id]
end

-- Every registered move, in registration order.
function SF.getMoves()
    local list = {}
    for _, id in ipairs(moveOrder) do
        list[#list + 1] = moves[id]
    end
    return list
end

function SF.canCustomizeChain(styleId)
    local style = SF.getStyle(styleId)
    return style ~= nil and style.attacks ~= nil and style.attacks.customChain ~= false
end

local function ownMove(style, move)
    for _, name in ipairs(style.attacks.combo) do
        if name == move then
            return true
        end
    end
    return false
end

-- Whether a chain may use the move now: a registered move, or one of the style's own.
local function usable(style, move)
    return type(move) == "string" and (moves[move] ~= nil or ownMove(style, move))
end

-- chainMoves(styleId): what a chain for the style may use, as { id, name, group, own, clip }: the library's moves, then
-- the style's own combo (own = true, its group the style's name).
function SF.chainMoves(styleId)
    local style = SF.getStyle(styleId)
    if not style or not style.attacks then
        return {}
    end
    local list = {}
    for _, move in ipairs(SF.getMoves()) do
        list[#list + 1] = { id = move.id, name = move.name, group = move.group, description = move.description,
            clip = move.clip }
    end
    local clips = style.attacks.clips or {}
    for _, name in ipairs(style.attacks.combo) do
        list[#list + 1] = { id = name, name = name, group = style.name, own = true, clip = clips[name] }
    end
    return list
end

function SF.setChain(character, styleId, chain)
    local style = SF.getStyle(styleId)
    if not style then
        error("StyleFramework.setChain: no style '" .. tostring(styleId) .. "'", 2)
    end
    if not SF.canCustomizeChain(styleId) then
        error("StyleFramework.setChain: style '" .. styleId .. "' has no attacks a player may change", 2)
    end
    local chains = SF._choices(character).chains
    if chain == nil then
        chains[styleId] = nil
        return
    end
    if type(chain) ~= "table" or #chain ~= SF.CHAIN_LENGTH then
        error("StyleFramework.setChain: a chain is a list of " .. SF.CHAIN_LENGTH .. " moves", 2)
    end
    local copy = {}
    for i = 1, SF.CHAIN_LENGTH do
        if not usable(style, chain[i]) then
            error("StyleFramework.setChain: '" .. tostring(chain[i]) .. "' is neither a registered move nor one of " ..
                "style '" .. styleId .. "''s own", 2)
        end
        copy[i] = chain[i]
    end
    chains[styleId] = copy
end

function SF.getChain(character, styleId)
    local chain = SF._choices(character).chains[styleId]
    if type(chain) ~= "table" then
        return nil
    end
    local copy = {}
    for i, move in ipairs(chain) do
        copy[i] = move
    end
    return copy
end

-- getCombo(character, style): the player's chain for the style when it's set and every move in it is loaded,
-- else the style's own combo.
function SF.getCombo(character, style)
    local own = style.attacks.combo
    if style.attacks.customChain == false then
        return own
    end
    local chain = SF._choices(character).chains[style.id]
    if type(chain) ~= "table" or #chain ~= SF.CHAIN_LENGTH then
        return own
    end
    for i = 1, SF.CHAIN_LENGTH do
        if not usable(style, chain[i]) then
            return own
        end
    end
    return chain
end

return SF
