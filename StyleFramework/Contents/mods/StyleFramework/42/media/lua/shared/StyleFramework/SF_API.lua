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
--       rest = "mymod.low_rest",       -- optional: the default pose (SF_Poses.lua) for the items it accepts, per kind:
--                                      -- rest, sneak, walk, sneakWalk, guard and aim. Without one, and with no pick
--                                      -- of the player's, the game's own animation plays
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
--   SFGuardPose        while guarding, the guard pose of what's held (SF_Poses.lua), "" with none
--   SFRestPose         standing still, not aiming or guarding, its rest pose, "" with none
--   SFSneakPose        the same while sneaking, its sneak pose
--   SFWalkPose         walking, its walk, "" with none; SFWalkScale is the speed its node plays at
--   SFSneakWalkPose    walking while sneaking, its sneak walk; SFSneakWalkScale likewise
--   SFAimPose          while aiming, its aiming stance
--   SFPrimaryLayer, SFSecondaryLayer, SFBothLayer   the layer of the item in that slot, "" with none
--                      (SF_Layers.lua)
--
-- Combat (SF_Combat.lua): hit guards that stop or soften any hit, whichever mod lands it (SF.addHitGuard), and NPC
-- kinds for the NPC mods (SF.registerNpcKind, SF.npcKind, SF.isNpc, SF.hitNpc; SF_NpcMods.lua has the built-in
-- ones). Guard (SF_Guard.lua): SF.isGuarding, SF.setGuarding, SF.onGuardChanged.
-- Bisection (SF_Bisection.lua): open registry for weapons/styles that bisect zombies at the waist (with crawling
-- upper-half survival and toppling lower-half debris): SF.registerBisection, SF.unregisterBisection, SF.bisectionFor,
-- SF.bisect, SF.isBisected.
-- Rituals (SF_Rituals.lua): sites players build, one tile or many (SF.registerRitualSite, SF.ritualSiteOnCreate), or a
-- shrine's rare rites (shrine = id), rituals performed there
-- for offerings (SF.registerRitual, SF.canPerformRitual, SF.performRitual), timed boons whose stats count in
-- SF.getAbilityStat / SF.getTrackStat (SF.registerBoon, SF.grantBoon, SF.hasBoon), and lasting zones
-- (SF.addRitualZone, SF.registerRitualZoneKind); SF.revealMapAround; a boon stat "xp:<mastery>" scales its XP.
--
-- Abilities (SF_Abilities.lua): things a player uses on a key, from any mod (spells, techniques): SF.registerAbility,
-- SF.registerResource (what they cost; endurance is built in), and the shared slots every mod's abilities go in
-- (SF.setAbilitySlot, SF.useAbility). The ability picker (in the Styles tab) and keys are the framework's
-- (SF_StylePage.lua, SF_InfoTab.lua); SF.toggleAbilities / SF.openAbilitiesTab open that picker.
-- Block abilities (class = "block"; SF_Block.lua) are the guard's: used only with the Guard key, never slotted or
-- listed. Each player picks one (SF.setGuardAbility, SF.getGuardAbilityId); SF.getActiveGuardAbility is the one in
-- use with what they hold (the pick, else the best auto fit), and it judges the hits on a raised guard. The
-- framework's own, sf_block, blocks a melee blow from in front with any melee weapon.
-- Per-item bound ability slots (SF_ItemAbilities.lua, loaded by SF_Abilities.lua): mods register capacity providers
-- (SF.registerItemAbilitySlots, up to SF.MAX_ITEM_ABILITY_SLOTS slots per item); SF.getItemAbilitySlotCount reads
-- capacity, SF.getItemAbilitySlotId / SF.getItemAbilitySlot / SF.setItemAbilitySlot read and bind abilities on the
-- item's modData (SFAbilities.slots, synced via syncItemModData on the server), and SF.useItemAbilitySlot casts
-- them.
--
-- Progression (SF_Enhancements.lua, SF_Progression.lua; docs/abilities.md): tracks that grow as abilities and items are
-- used and open enhancement slots. SF.registerProgressionTrack / SF.registerEnhancement define them;
-- SF.getProgression reports points and slots; SF.getAbilityStat / SF.getTrackStat add up what's equipped;
-- SF.awardProgression / SF.awardAbilityProgression give points where the world is kept (casts that affect something
-- and swings that hit do by themselves; an ability's server function returns SF.NO_TARGET when it found nothing to
-- affect, and SF.awardOnce is for work that comes later); SF.equipEnhancement / SF.unequipEnhancement fill or clear a
-- slot (relayed in multiplayer); SF.getEquippedEnhancements and SF.hasEnhancement read it back;
-- SF.onProgressionChanged subscribes to changes. State persists in modData under StyleFramework.progression.
--
-- Masteries (SF_Mastery.lua; docs/abilities.md): one overall game skill, 0 to 10, for a mod's abilities.
-- SF.registerMastery defines one; SF.getMasteryLevel and SF.masteryScale read it; SF.awardMastery trains it (casts do
-- by themselves);
-- SF.hasMastery(id, level) is a `known` for poses and abilities that open at a level.
--
-- Player picks, disabled styles, the player's chain and guard poses (SF_Moves.lua) and chosen layer (SF_Layers.lua)
-- persist in the player's modData under "StyleFramework". (SF.choose's per-item picks stay in the API, but the
-- Styles page no longer offers them: the chain is the player's.)
local Loadout = require "StyleFramework/SF_Loadout"
local Match = require "StyleFramework/SF_Match"
local Validate = require "StyleFramework/SF_StyleValidate"

local SF = StyleFramework or {}
StyleFramework = SF

SF.VERSION = 2
SF.trace = SF.trace or false
SF.SLOTS = { "primary", "secondary", "both" }
SF.VARIABLES = {
    active = "SFActive", primary = "SFPrimaryStyle", secondary = "SFSecondaryStyle", both = "SFBothStyle",
    move = "SFMove", heavy = "SFHeavy", guard = "SFGuard", guardPose = "SFGuardPose", guardWalking = "SFWalking",
    restPose = "SFRestPose", sneakPose = "SFSneakPose", aimPose = "SFAimPose",
    walkPose = "SFWalkPose", sneakWalkPose = "SFSneakWalkPose",
    walkScale = "SFWalkScale", sneakWalkScale = "SFSneakWalkScale",
    primaryLayer = "SFPrimaryLayer", secondaryLayer = "SFSecondaryLayer", bothLayer = "SFBothLayer",
}

local SLOT_SET = Validate.SLOT_SET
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

-- Validation of acceptance lists and style definitions lives in SF_StyleValidate.lua.
local checkItems = Validate.checkItems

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
    local problem = Validate.checkDefinition(definition, styles)
    if problem then
        error(problem, 2)
    end
    local id = definition.id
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
    -- Guard poses picked per hold (SF_Poses.lua): hold -> pose id.
    if type(mine.guards) ~= "table" then
        mine.guards = {}
    end
    -- The other kinds, the same way.
    if type(mine.rests) ~= "table" then
        mine.rests = {}
    end
    if type(mine.sneaks) ~= "table" then
        mine.sneaks = {}
    end
    if type(mine.aims) ~= "table" then
        mine.aims = {}
    end
    if type(mine.walks) ~= "table" then
        mine.walks = {}
    end
    if type(mine.sneakWalks) ~= "table" then
        mine.sneakWalks = {}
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

-- The selector (getCandidates, pick, getActiveStyle(s), describe, gripsFor, catalogue, onStyleChanged, update,
-- refresh, reset, markDirty, initVariables) lives in SF_Selection.lua; setup puts it on SF with the registry above.
local Selection = require "StyleFramework/SF_Selection"
Selection.setup(SF, { styles = styles, order = order, listeners = listeners, players = players,
    choices = choices, call = call, trace = trace })
local knownBy = Selection.knownBy

-- For the framework's own modules (SF_Attacks.lua): call a style's function the way the selector does. Not part of
-- the public API.
SF._callStyle = call
SF._knownBy = knownBy

return SF
