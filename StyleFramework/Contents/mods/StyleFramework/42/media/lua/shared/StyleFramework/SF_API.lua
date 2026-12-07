-- Style Framework's public API. Other mods build on what's here: keep it backward compatible once released.
--
--   local SF = require "StyleFramework/SF_API"
--
-- Hand slots. Everything a character holds is in one of three slots (SF_Loadout.lua):
--   "both"        one item in both hands, or both hands empty
--   "primary"     the main hand, when both isn't in use (an item, or empty)
--   "secondary"   the off hand, when both isn't in use (an item, or empty)
-- Either both is live, or primary and secondary are. Each live slot has its own active style, so a main-hand style
-- and an off-hand style run at the same time.
--
-- A style belongs to one slot, and is registered once, when its mod's Lua loads:
--
--   SF.registerStyle{
--       id = "mymod_staff",            -- unique; prefix it with your mod's
--       slot = "both",                 -- "primary", "secondary" or "both"
--       items = { "Base.Spear", "Base.SpearCrafted" }, -- required: the acceptance filter, the items the style is
--                                      -- for, in its slot: full types, or "empty" for an empty hand. Explicit on
--                                      -- purpose: what's accepted is exactly what's listed, and other mods add their
--                                      -- items with SF.acceptItems. There are no catch-all styles: an item no style
--                                      -- accepts gets the game's default behavior
--       match = { aiming = true },     -- optional: more conditions on the whole loadout (worn items, the other
--                                      -- hand, aiming...), see SF_Match.lua
--       matches = function(character, loadout, item) return true end, -- optional; with match, both must hold
--       name = "UI_MyMod_Style_Staff", -- translation key (or plain text)
--       group = "UI_MyMod_Group",      -- optional label shown with the name
--       description = "UI_MyMod_Style_Staff_Desc", -- optional; shown in the style window
--       priority = 0,                  -- the default among the slot's fitting styles; higher wins
--       known = function(character) return true end, -- optional; false keeps the style out (learning, mastery)
--       onActivate = function(character, slot, item, loadout) end,
--       onDeactivate = function(character, slot) end,
--       attacks = {                    -- optional, main hand or both hands only (the hand that attacks); see
--           combo = { "cut1", "cut2", "cut3" }, -- SF_Attacks.lua. The moves a run of swings goes through
--           window = 1.0,              -- seconds after a swing ends that the next one continues the chain
--           heavy = { move = "heavy", endurance = 0.08, fatigue = 0.004 }, -- with heavy attacks on (Caps Lock):
--                                      -- the move, and what it costs (endurance and fatigue, 0-1). Or
--                                      -- heavy = { combo = { "slam", "cleave" }, ... }: a chain of heavy moves,
--                                      -- one per swing. With the Continuous heavy attacks option off (the
--                                      -- default), each click fires the next heavy and holding the button
--                                      -- after a heavy swing attacks no more until it is released
--           onSwing = function(character, slot, move, weapon) end, -- optional, after each counted swing
--           customChain = false,       -- optional: players may build a chain of their own for the style (four
--                                      -- moves from the move library and the style's own combo; SF_Moves.lua)
--                                      -- unless this is false
--           clips = { cut1 = "Bob_AttackBat01_Hit" }, -- optional: the clip each of the style's own moves plays,
--                                      -- so the chain editor's preview can show it (moves without one aren't
--                                      -- previewed)
--       },
--   }
--
--       rest = "mymod.low_rest",       -- optional: the default rest pose (SF.registerRestPose) for the items it
--                                      -- accepts, held standing, not aiming or guarding; the weapon rests in
--                                      -- the pose's grip
--       sneak = "mymod.low_sneak",     -- optional: the same while sneaking (SF.registerSneakPose)
--       guard = "mymod.high_guard",    -- optional: the default guard pose (SF.registerGuardPose) for the items it
--                                      -- accepts, held while the Guard key is down
--
-- A player has one chain of their own, for every melee weapon, built from the move library and styles' own moves;
-- each move's grip decides the hands the weapon is in before its swing (SF_Moves.lua: SF.registerMove,
-- SF.setChain, SF.getCombo; SF_Grip.lua). Without one, the attacking style's combo is the chain.
--
-- Fields the framework doesn't know yet (actions, resources, learn, ...) are kept on the style untouched.
--
-- Selection, per local player and live slot, whenever the loadout changes: the candidates are the slot's styles
-- that are enabled, known and fit (the slot's item is accepted, then match and matches). The player's pick for
-- the item in that slot wins (SF.choose: "katana in the main hand uses this style"); with none, the highest
-- priority, then the earliest registered. With no candidate the slot has no style, and the game's own behavior
-- runs for it.
--
-- Animation variables the framework owns (styles' AnimSets read them; only the framework sets them):
--   SFActive           true while any slot has a style
--   SFPrimaryStyle     the main-hand style's id, "" with none
--   SFSecondaryStyle   the off-hand style's id, "" with none
--   SFBothStyle        the both-hands style's id, "" with none
--   SFMove             the move the attacking hand's style plays on its next (or current) swing, "" with none
--   SFHeavy            true while heavy attacks are on
--   SFGuard            true while the player holds their guard up (the Guard key; SF_Guard.lua)
--   SFGuardPose        while guarding, the guard pose of the held item (SF_Moves.lua), "" with none
--   SFRestPose         standing still with a melee weapon, not aiming or guarding, its rest pose, "" with none
--   SFSneakPose        the same while sneaking, its sneak pose
--   SFPrimaryLayer, SFSecondaryLayer, SFBothLayer   the layer of the item in that slot, "" with none
--                      (SF_Layers.lua)
--
-- Combat (SF_Combat.lua): hit guards that stop or soften any hit, whichever mod lands it (SF.addHitGuard), and NPC
-- kinds for the NPC mods (SF.registerNpcKind, SF.npcKind, SF.isNpc, SF.hitNpc; SF_NpcMods.lua has the built-in
-- ones). Guard (SF_Guard.lua): SF.isGuarding, SF.setGuarding, SF.onGuardChanged.
--
-- Abilities (SF_Abilities.lua): things a player uses on a key, from any mod (spells, techniques): SF.registerAbility,
-- SF.registerResource (what they cost; endurance is built in), and the shared slots every mod's abilities go in
-- (SF.setAbilitySlot, SF.useAbility). The ability picker (in the Styles tab) and keys are the framework's
-- (SF_StylePage.lua, SF_InfoTab.lua); SF.toggleAbilities / SF.openAbilitiesTab open that picker.
-- Block abilities (class = "block"; SF_Block.lua) are the guard's: used only with the Guard key, never slotted or
-- listed. Each player picks one (SF.setGuardAbility, SF.getGuardAbilityId); SF.getActiveGuardAbility is the one in
-- use with what they hold (the pick, else the best auto fit), and it judges the hits on a raised guard. The
-- framework's own, sf_block, blocks a melee blow from in front with any melee weapon.
--
-- Enhancements (SF_Enhancements.lua): progression tracks and the enhancement slots they unlock.
-- SF.registerProgressionTrack / SF.getProgressionTrack define tracks; SF.findTracksForAbility and
-- SF.findTracksForItem find the tracks an ability or item feeds. Points come from abilities used (SF_Abilities.lua)
-- and settled swings with a track's items/tags (SF_Attacks.lua) via SF.addProgressionPoints; SF.getProgression
-- reports points and slots, which unlock at the track's thresholds. SF.registerEnhancement, SF.getEnhancement and
-- SF.getEnhancementsFor define what can be slotted; SF.equipEnhancement / SF.unequipEnhancement fill or clear a
-- slot (relayed client->server in multiplayer); SF.getEquippedEnhancements and SF.hasEnhancement read it back;
-- SF.onProgressionChanged subscribes to changes. State persists in modData under StyleFramework.progression.
--
-- Player picks, disabled styles, the player's chain and guard poses (SF_Moves.lua) and chosen layer (SF_Layers.lua)
-- persist in the player's modData under "StyleFramework". (SF.choose's per-item picks stay in the API, but the
-- Styles page no longer offers them: the chain is the player's.)
local Loadout = require "StyleFramework/SF_Loadout"
local Match = require "StyleFramework/SF_Match"

local SF = StyleFramework or {}
StyleFramework = SF

SF.VERSION = 2
SF.trace = SF.trace or false
SF.SLOTS = { "primary", "secondary", "both" }
SF.VARIABLES = {
    active = "SFActive", primary = "SFPrimaryStyle", secondary = "SFSecondaryStyle", both = "SFBothStyle",
    move = "SFMove", heavy = "SFHeavy", guard = "SFGuard", guardPose = "SFGuardPose", guardWalking = "SFWalking",
    restPose = "SFRestPose", sneakPose = "SFSneakPose", aimPose = "SFAimPose",
    primaryLayer = "SFPrimaryLayer", secondaryLayer = "SFSecondaryLayer", bothLayer = "SFBothLayer",
}

local SLOT_SET = { primary = true, secondary = true, both = true }
local styles = {}       -- id -> style
local order = {}        -- ids, in registration order
local listeners = {}    -- onStyleChanged functions
local players = {}      -- playerNum -> { active = { slot = id }, signature = string, dirty = bool }

local MODDATA = "StyleFramework"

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

-- The key a pick is stored under: the item's full type, or "empty" for an empty hand.
function SF.itemKey(item)
    return item and item:getFullType() or "empty"
end

-- Registry ----------------------------------------------------------------------------------------------------

local pending = {}  -- style id -> item keys accepted before the style registered

-- Validation of an acceptance list: nil, or a message naming what's wrong.
local function checkItems(items)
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

-- Validation of a style's attacks: nil, or a message naming what's wrong.
local MOVE_PATTERN = "^[%w_]+$"
local function checkAttacks(attacks, slot)
    if attacks == nil then
        return nil
    end
    if type(attacks) ~= "table" then
        return "attacks must be a table"
    end
    if slot == "secondary" then
        return "attacks are for the attacking hand: slot \"primary\" or \"both\""
    end
    for field in pairs(attacks) do
        if field ~= "combo" and field ~= "window" and field ~= "heavy" and field ~= "onSwing"
                and field ~= "customChain" and field ~= "clips" then
            return "attacks has an unknown field '" .. tostring(field) .. "'"
        end
    end
    if attacks.customChain ~= nil and type(attacks.customChain) ~= "boolean" then
        return "attacks.customChain must be true or false"
    end
    if attacks.clips ~= nil then
        if type(attacks.clips) ~= "table" then
            return "attacks.clips must be a table of move name = clip name"
        end
        for move, clip in pairs(attacks.clips) do
            if type(move) ~= "string" or type(clip) ~= "string" or clip == "" then
                return "attacks.clips must be a table of move name = clip name"
            end
        end
    end
    if type(attacks.combo) ~= "table" or #attacks.combo == 0 then
        return "attacks.combo must be a non-empty list of move names"
    end
    for i, move in ipairs(attacks.combo) do
        if type(move) ~= "string" or not move:find(MOVE_PATTERN) then
            return "attacks.combo[" .. i .. "] must be a move name (letters, digits, _)"
        end
    end
    if attacks.window ~= nil and (type(attacks.window) ~= "number" or attacks.window < 0) then
        return "attacks.window must be a number of seconds"
    end
    if attacks.onSwing ~= nil and type(attacks.onSwing) ~= "function" then
        return "attacks.onSwing must be a function"
    end
    local heavy = attacks.heavy
    if heavy ~= nil then
        if type(heavy) ~= "table" then
            return "attacks.heavy must be { move = name } or { combo = { names } }, with endurance and fatigue"
        end
        local hasMove, hasCombo = heavy.move ~= nil, heavy.combo ~= nil
        if hasMove == hasCombo then
            return "attacks.heavy needs exactly one of move (a name) or combo (a list of names)"
        end
        if hasMove and (type(heavy.move) ~= "string" or not heavy.move:find(MOVE_PATTERN)) then
            return "attacks.heavy.move must be a move name (letters, digits, _)"
        end
        if hasCombo then
            if type(heavy.combo) ~= "table" or #heavy.combo == 0 then
                return "attacks.heavy.combo must be a non-empty list of move names"
            end
            for i, move in ipairs(heavy.combo) do
                if type(move) ~= "string" or not move:find(MOVE_PATTERN) then
                    return "attacks.heavy.combo[" .. i .. "] must be a move name (letters, digits, _)"
                end
            end
        end
        for field, value in pairs(heavy) do
            if field ~= "move" and field ~= "combo" and field ~= "endurance" and field ~= "fatigue" then
                return "attacks.heavy has an unknown field '" .. tostring(field) .. "'"
            end
            if (field == "endurance" or field == "fatigue") and
                (type(value) ~= "number" or value < 0 or value > 1) then
                return "attacks.heavy." .. field .. " must be a number from 0 to 1"
            end
        end
    end
    return nil
end

-- A type no item script has is warned about once (a typo, or a mod that isn't loaded); it's kept, and matches
-- nothing until the item exists. Styles register while Lua loads, maybe before the item scripts, so the check
-- waits for the game to start.
local checkedTypes, uncheckedTypes, scriptsReady = {}, {}, false
local function checkType(key)
    if checkedTypes[key] then
        return
    end
    checkedTypes[key] = true
    local ok, script = pcall(function() return getScriptManager():FindItem(key) end)
    if ok and script == nil then
        print("[StyleFramework] no item " .. key .. " (a typo, or its mod isn't loaded); styles accepting it " ..
            "match nothing for it")
    end
end
local function warnIfUnknown(key)
    if key == "empty" then
        return
    end
    if scriptsReady then
        checkType(key)
    else
        uncheckedTypes[#uncheckedTypes + 1] = key
    end
end
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        scriptsReady = getScriptManager ~= nil
        if scriptsReady then
            for _, key in ipairs(uncheckedTypes) do
                checkType(key)
            end
        end
        uncheckedTypes = {}
    end)
end

local function addAccepted(style, items)
    for _, key in ipairs(items) do
        style.accepts[key] = true
        warnIfUnknown(key)
    end
end

local function markAllDirty()
    for _, state in pairs(players) do
        state.dirty = true
    end
end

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
    if not SLOT_SET[definition.slot] then
        error("StyleFramework.registerStyle(" .. id .. "): slot must be \"primary\", \"secondary\" or \"both\"", 2)
    end
    for _, field in ipairs({ "matches", "known", "onActivate", "onDeactivate" }) do
        if definition[field] ~= nil and type(definition[field]) ~= "function" then
            error("StyleFramework.registerStyle(" .. id .. "): " .. field .. " must be a function", 2)
        end
    end
    if definition.priority ~= nil and type(definition.priority) ~= "number" then
        error("StyleFramework.registerStyle(" .. id .. "): priority must be a number", 2)
    end
    if definition.item ~= nil then
        error("StyleFramework.registerStyle(" .. id .. "): `item` is replaced by `items`, a list of full types " ..
            "(or \"empty\")", 2)
    end
    local problem = checkItems(definition.items)
    if problem then
        error("StyleFramework.registerStyle(" .. id .. "): " .. problem, 2)
    end
    problem = checkAttacks(definition.attacks, definition.slot)
    if problem then
        error("StyleFramework.registerStyle(" .. id .. "): " .. problem, 2)
    end
    local compiled
    if definition.match ~= nil then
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
    style.items = nil
    style.accepts = {}
    styles[id] = style
    order[#order + 1] = id
    addAccepted(style, definition.items)
    -- Items other mods accepted for this style before it registered.
    if pending[id] then
        addAccepted(style, pending[id])
        pending[id] = nil
    end
    -- A style registered after players exist (a mod loading late) gets a chance at them.
    markAllDirty()
    trace("registered " .. id .. " (" .. style.slot .. ")")
    return style
end

function SF.getStyle(id)
    return styles[id]
end

-- acceptItems(id, items): adds items (full types, or "empty") to a style's acceptance filter, so the style fits
-- them and the style window lists it under them. For mods that add items to another mod's style: "my new sword uses
-- Kenjutsu". It works before the style registers (the items wait for it), so load order doesn't matter.
function SF.acceptItems(id, items)
    if type(id) ~= "string" or id == "" then
        error("StyleFramework.acceptItems: expected a style id", 2)
    end
    local problem = checkItems(items)
    if problem then
        error("StyleFramework.acceptItems(" .. id .. "): " .. problem, 2)
    end
    local style = styles[id]
    if style then
        addAccepted(style, items)
        markAllDirty()
    else
        local waiting = pending[id] or {}
        for _, key in ipairs(items) do
            waiting[#waiting + 1] = key
        end
        pending[id] = waiting
    end
    trace("accepted " .. table.concat(items, ", ") .. " for " .. id)
end

-- getAcceptedItems(id): the style's acceptance filter, sorted; empty for an unknown style.
function SF.getAcceptedItems(id)
    local list = {}
    local style = styles[id]
    for key in pairs(style and style.accepts or {}) do
        list[#list + 1] = key
    end
    table.sort(list)
    return list
end

-- accepts(id, item): whether the style accepts the item (an item, a full type, or nil / "empty" for an empty hand).
function SF.accepts(id, item)
    local style = styles[id]
    local key = type(item) == "string" and item or SF.itemKey(item)
    return style ~= nil and style.accepts[key] == true
end

-- All styles, in registration order; with a slot, just that slot's.
function SF.getStyles(slot)
    local list = {}
    for _, id in ipairs(order) do
        if not slot or styles[id].slot == slot then
            list[#list + 1] = styles[id]
        end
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
    -- Version 1 kept one list of recent choices for all styles; picks are per slot and item since version 2.
    if mine.version ~= 2 then
        mine.version = 2
        mine.recent = nil
    end
    if type(mine.picks) ~= "table" then
        mine.picks = {}
    end
    for slot in pairs(SLOT_SET) do
        if type(mine.picks[slot]) ~= "table" then
            mine.picks[slot] = {}
        end
    end
    if type(mine.disabled) ~= "table" then
        mine.disabled = {}
    end
    -- Version 2 kept chains per style (mine.chains); since version 3 a player has one chain (mine.chain, a list of
    -- move refs: SF_Moves.lua), whatever they hold. The old per-style chains named a style's own moves bare, so
    -- they're dropped.
    if mine.chainVersion ~= 3 then
        mine.chainVersion = 3
        mine.chains = nil
        mine.chain = nil
    end
    -- Guard poses picked per item (SF_Moves.lua): full type -> pose id.
    if type(mine.guards) ~= "table" then
        mine.guards = {}
    end
    -- Rest poses picked per item, the same way.
    if type(mine.rests) ~= "table" then
        mine.rests = {}
    end
    if type(mine.sneaks) ~= "table" then
        mine.sneaks = {}
    end
    if type(mine.aims) ~= "table" then
        mine.aims = {}
    end
    return mine
end
SF._choices = choices -- for SF_Moves.lua's chains; not part of the public API

function SF.isEnabled(character, id)
    return choices(character).disabled[id] ~= true
end

function SF.setEnabled(character, id, enabled)
    choices(character).disabled[id] = (enabled == false) or nil
    SF.refresh(character)
end

-- The item key a pick is for: an explicit key (a full type, or "empty"), an item, or what the slot holds now.
local function keyFor(character, slot, item)
    if type(item) == "string" then
        return item
    end
    if item ~= nil then
        return SF.itemKey(item)
    end
    local held = Loadout.take(character).slots[slot]
    if not held.live then
        return nil
    end
    return SF.itemKey(held.item)
end

-- choose: makes id the player's pick for an item in its slot, so it wins whenever it fits that item there. `item`
-- is an item, a full type ("Base.Katana") or "empty"; omitted, what the slot holds now. Picks of styles not loaded
-- right now are kept, so removing a mod for a while doesn't lose them.
function SF.choose(character, slot, id, item)
    local style = styles[id]
    if not style then
        error("StyleFramework.choose: no style '" .. tostring(id) .. "'", 2)
    end
    if style.slot ~= slot then
        error("StyleFramework.choose: style '" .. id .. "' is for the " .. style.slot .. " slot, not " ..
            tostring(slot), 2)
    end
    local key = keyFor(character, slot, item)
    if not key then
        error("StyleFramework.choose: the " .. slot .. " slot isn't in use; name the item", 2)
    end
    choices(character).picks[slot][key] = id
    SF.refresh(character)
end

-- forget: drops the pick for an item in a slot (same `item` as choose), so priority picks again.
function SF.forget(character, slot, item)
    local key = keyFor(character, slot, item)
    if key then
        choices(character).picks[slot][key] = nil
    end
    SF.refresh(character)
end

-- getPick: the id picked for an item in a slot (same `item` as choose), or nil.
function SF.getPick(character, slot, item)
    local key = keyFor(character, slot, item)
    return key and choices(character).picks[slot][key] or nil
end

-- Selection ---------------------------------------------------------------------------------------------------

local function knownBy(style, character)
    return not style.known or call(style, "known", style.known, character) and true or false
end

-- Whether the style fits its slot in this loadout (live, item, match, matches), whatever the player knows or has
-- disabled.
local function fitsSlot(style, character, loadout)
    local held = loadout.slots[style.slot]
    if not held.live then
        return false
    end
    if not style.accepts[SF.itemKey(held.item)] then
        return false
    end
    if style.compiledMatch and not call(style, "match", style.compiledMatch, character, loadout) then
        return false
    end
    if style.matches and not call(style, "matches", style.matches, character, loadout, held.item) then
        return false
    end
    return true
end

-- getCandidates: the slot's styles that could be active with this loadout (enabled, known and fitting), best first
-- by priority then registration. The selector's pick is SF.pick.
function SF.getCandidates(character, slot, loadout)
    loadout = loadout or Loadout.take(character)
    local mine = choices(character)
    local list = {}
    for _, id in ipairs(order) do
        local style = styles[id]
        if style.slot == slot and not mine.disabled[id] and knownBy(style, character) and
            fitsSlot(style, character, loadout) then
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

function SF.pick(character, slot, loadout)
    loadout = loadout or Loadout.take(character)
    local candidates = SF.getCandidates(character, slot, loadout)
    local picked = choices(character).picks[slot][SF.itemKey(loadout.slots[slot].item)]
    for _, style in ipairs(candidates) do
        if style.id == picked then
            return style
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
        state = { dirty = true, active = {} }
        players[num] = state
    end
    return state
end

-- The active style in a slot for a local player, or nil. Other players' styles reach this client only as animation
-- variables, through the multiplayer relay (SF_Relay.lua).
function SF.getActiveStyle(character, slot)
    local state = isLocal(character) and players[character:getPlayerNum()]
    local id = state and state.active[slot]
    return id and styles[id] or nil
end

-- { primary = style, secondary = style, both = style }, each nil when that slot has no style.
function SF.getActiveStyles(character)
    local active = {}
    for _, slot in ipairs(SF.SLOTS) do
        active[slot] = SF.getActiveStyle(character, slot)
    end
    return active
end

-- describe: for a style window or any other UI. A list of the three slots, each
--   { slot, live, item (what the slot holds, nil when empty), active (its style or nil), entries }
-- where entries are the slot's styles in registration order, each
--   { style, known, fits (fits the loadout), enabled, active, picked (the player's pick for the slot's item) }.
function SF.describe(character, loadout)
    loadout = loadout or Loadout.take(character)
    local mine = choices(character)
    local list = {}
    for _, slot in ipairs(SF.SLOTS) do
        local held = loadout.slots[slot]
        local active = SF.getActiveStyle(character, slot)
        local picked = held.live and mine.picks[slot][SF.itemKey(held.item)] or nil
        local entries = {}
        for _, id in ipairs(order) do
            local style = styles[id]
            if style.slot == slot then
                entries[#entries + 1] = {
                    style = style,
                    known = knownBy(style, character),
                    fits = fitsSlot(style, character, loadout),
                    enabled = not mine.disabled[id],
                    active = active == style,
                    picked = picked == id,
                }
            end
        end
        list[#list + 1] = { slot = slot, live = held.live, item = held.item, active = active, entries = entries }
    end
    return list
end

-- Every item in a character's inventory, bags included (a few levels deep).
local MAX_DEPTH = 4
local function walkInventory(container, visit, depth)
    local items = container and container:getItems()
    if not items or depth > MAX_DEPTH then
        return
    end
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        visit(item)
        if instanceof(item, "InventoryContainer") then
            walkInventory(item:getInventory(), visit, depth + 1)
        end
    end
end

-- gripsFor(item): the slots an item can be held in, in SF.SLOTS order; nil is empty hands (all three). It follows
-- the game's own equip rules, read from the item, so items from any mod work without being listed anywhere:
-- clothing and edible food aren't held; an item that requires both hands is held only in both; a two-handed weapon
-- can be held in either hand or both; anything else in either hand. A mod with items the game treats differently
-- may replace it (wrap the previous function, and return a list of slot names).
function SF.gripsFor(item)
    if item == nil then
        return { "primary", "secondary", "both" }
    end
    local category = item:getCategory()
    if category == "Clothing" then
        return {}
    end
    if category == "Food" then
        local script = item:getScriptItem()
        local edible = not (script and script:isCantEat() and not script:getOpeningRecipe())
        if edible then
            return {}
        end
    end
    if item:isRequiresEquippedBothHands() then
        return { "both" }
    end
    if item:isTwoHandWeapon() then
        return { "primary", "secondary", "both" }
    end
    return { "primary", "secondary" }
end

-- catalogue: everything a character carries that can be held, and the styles for it, for a style window organised
-- by item. A list, one per item type in the inventory (bags included) that can be held, and one for empty hands
-- (key "empty"), each
--   { key (SF.itemKey), id (unique in the list), item (an example of it; nil for empty hands), name,
--     held = { slot = true } (the slots holding it now), grips, layers }
-- where grips are the slots it can be held in (SF.gripsFor, plus any slot holding it now), in SF.SLOTS order, each
--   { slot, held (this slot holds it now), entries }
-- and entries are the styles for the item in that slot, in registration order (none: the game's default behavior),
-- each
--   { style, known, enabled, picked (the player's pick for this item in this slot), active, fits (fits the
--     loadout now; only when the slot holds it) }.
-- The acceptance filter alone decides which styles are listed; `match` and `matches` (worn items, aiming...) count in
-- `fits`. An item a layer accepts (SF_Layers.lua, usually by a tag) gets an entry of its own, since layers are per
-- item: id "<full type>#<item id>", its tag labels after the name, and
--   layers = { assigned = layer id or nil, entries = { { layer, known, assigned } } }
-- (nil for every other entry). Order: what's held, then empty hands, then by name. `held` for empty hands names
-- only the slots empty
-- hands have styles for: an empty off hand beside a katana isn't what the player is fighting with.
local function hasLayerEntry(character, item)
    return item ~= nil and SF._layerEntries ~= nil and SF._layerEntries(character, item) ~= nil
end

function SF.catalogue(character, loadout)
    loadout = loadout or Loadout.take(character)
    local mine = choices(character)
    local seen, list, rank = {}, {}, {}
    local function add(item)
        local key = SF.itemKey(item)
        local layers = SF._layerEntries and SF._layerEntries(character, item) or nil
        local id = layers and (key .. "#" .. tostring(item:getID())) or key
        if seen[id] then
            return
        end
        seen[id] = true
        local ok, grips = pcall(SF.gripsFor, item)
        if not ok or type(grips) ~= "table" then
            grips = {}
        end
        local canHold = {}
        for _, slot in ipairs(grips) do
            canHold[slot] = true
        end
        local name = item and item:getDisplayName() or ""
        if layers then
            for _, label in ipairs(SF._tagLabels(item)) do
                name = name .. " (" .. label .. ")"
            end
        end
        local entry = { key = key, id = id, item = item, held = {}, grips = {}, name = name, layers = layers }
        for _, slot in ipairs(SF.SLOTS) do
            local held = loadout.slots[slot]
            -- A layered entry is one item, so only that item counts as held; others go by type.
            local holdsIt
            if layers then
                holdsIt = held.live and held.item == item
            else
                holdsIt = held.live and SF.itemKey(held.item) == key and not hasLayerEntry(character, held.item)
            end
            if canHold[slot] or holdsIt then
                local active = holdsIt and SF.getActiveStyle(character, slot) or nil
                local entries = {}
                for _, styleId in ipairs(order) do
                    local style = styles[styleId]
                    if style.slot == slot and style.accepts[key] then
                        entries[#entries + 1] = {
                            style = style,
                            known = knownBy(style, character),
                            enabled = not mine.disabled[styleId],
                            picked = mine.picks[slot][key] == styleId,
                            active = active == style,
                            fits = holdsIt and fitsSlot(style, character, loadout) or false,
                        }
                    end
                end
                if holdsIt and (key ~= "empty" or #entries > 0) then
                    entry.held[slot] = true
                end
                entry.grips[#entry.grips + 1] = { slot = slot, held = holdsIt, entries = entries }
            end
        end
        if #entry.grips > 0 then
            local held = false
            for _ in pairs(entry.held) do
                held = true
            end
            rank[entry] = held and (#list + 1) or (key == "empty" and 1000) or 2000
            list[#list + 1] = entry
        end
    end
    for _, slot in ipairs(SF.SLOTS) do
        local held = loadout.slots[slot]
        if held.live then
            add(held.item)
        end
    end
    add(nil)
    walkInventory(character:getInventory(), add, 1)
    table.sort(list, function(a, b)
        if rank[a] ~= rank[b] then
            return rank[a] < rank[b]
        end
        return a.name < b.name
    end)
    return list
end

-- onStyleChanged(fn(character, slot, newStyle, oldStyle, loadout)): called for each slot whose style changes.
function SF.onStyleChanged(fn)
    if type(fn) ~= "function" then
        error("StyleFramework.onStyleChanged: expected a function", 2)
    end
    listeners[#listeners + 1] = fn
end

local function setVariables(character, active)
    local any = false
    for _, slot in ipairs(SF.SLOTS) do
        character:setVariable(SF.VARIABLES[slot], active[slot] or "")
        any = any or active[slot] ~= nil
    end
    character:setVariable(SF.VARIABLES.active, any)
end

-- Switches each slot's style: every outgoing style's onDeactivate first (so a slot giving way is cleared before
-- another takes over), then the variables, then every incoming style's onActivate, then the listeners.
local function activate(character, state, picks, loadout)
    local changes = {}
    for _, slot in ipairs(SF.SLOTS) do
        local old = state.active[slot] and styles[state.active[slot]] or nil
        local new = picks[slot]
        if old ~= new then
            changes[#changes + 1] = { slot = slot, old = old, new = new }
        end
    end
    if #changes == 0 then
        return
    end
    for _, change in ipairs(changes) do
        if change.old and change.old.onDeactivate then
            call(change.old, "onDeactivate", change.old.onDeactivate, character, change.slot)
        end
    end
    for _, change in ipairs(changes) do
        state.active[change.slot] = change.new and change.new.id or nil
    end
    setVariables(character, state.active)
    for _, change in ipairs(changes) do
        if change.new and change.new.onActivate then
            call(change.new, "onActivate", change.new.onActivate, character, change.slot,
                loadout.slots[change.slot].item, loadout)
        end
    end
    for _, change in ipairs(changes) do
        trace("player " .. character:getPlayerNum() .. " " .. change.slot .. ": " ..
            (change.old and change.old.id or "none") .. " -> " .. (change.new and change.new.id or "none"))
        for _, fn in ipairs(listeners) do
            local ok, problem = pcall(fn, character, change.slot, change.new, change.old, loadout)
            if not ok then
                print("[StyleFramework] an onStyleChanged listener failed: " .. tostring(problem))
            end
        end
    end
end

-- update: re-resolves a local player's slots if the loadout changed (or something marked it dirty). Called by the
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
    local picks = {}
    for _, slot in ipairs(SF.SLOTS) do
        picks[slot] = SF.pick(character, slot, loadout)
    end
    activate(character, state, picks, loadout)
end

-- refresh: re-resolve now (after a pick, an enable/disable, or a change a style's `known` depends on).
function SF.refresh(character)
    SF.update(character, true)
end

-- reset: forgets a local player's active styles without calling onDeactivate (the character is gone: death, a new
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
    setVariables(character, {})
    character:setVariable(SF.VARIABLES.move, "")
    character:setVariable(SF.VARIABLES.heavy, false)
    for _, slot in ipairs(SF.SLOTS) do
        character:setVariable(SF.VARIABLES[slot .. "Layer"], "")
    end
end

-- For the framework's own modules (SF_Attacks.lua): call a style's function the way the selector does. Not part of
-- the public API.
SF._callStyle = call
SF._knownBy = knownBy

return SF
