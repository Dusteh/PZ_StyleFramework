-- Style Framework: the selector (moved from SF_API.lua's "Selection" section). Which style each live slot of a
-- local player gets, the switch between styles (onDeactivate, the variables, onActivate, onStyleChanged), and the
-- views for a style window (describe, catalogue).
--
--   local Selection = require "StyleFramework/SF_Selection"
--   Selection.setup(SF, { styles = ..., order = ..., listeners = ..., players = ..., choices = ..., call = ...,
--       trace = ... })
--
-- SF_API.lua calls setup once with its registry and helpers, and setup puts the selector's functions on SF (the
-- public names are SF.*; see SF_API.lua). Loading this file defines no globals and has no side effects.
local Loadout = require "StyleFramework/SF_Loadout"

local Selection = {}

-- What SF_API.lua hands over in setup: SF itself, its registry and its helpers.
local SF
local styles, order, listeners, players
local choices, call, trace

local function knownBy(style, character)
    return not style.known or call(style, "known", style.known, character) and true or false
end
Selection.knownBy = knownBy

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
local function getCandidates(character, slot, loadout)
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

local function pick(character, slot, loadout)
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

local function getLoadout(character)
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
local function getActiveStyle(character, slot)
    local state = isLocal(character) and players[character:getPlayerNum()]
    local id = state and state.active[slot]
    return id and styles[id] or nil
end

-- { primary = style, secondary = style, both = style }, each nil when that slot has no style.
local function getActiveStyles(character)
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
local function describe(character, loadout)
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
local function gripsFor(item)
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

-- The slots an item can be held in (SF.gripsFor; a failing or odd replacement counts as none), as a set.
local function holdableSlots(item)
    local ok, grips = pcall(SF.gripsFor, item)
    if not ok or type(grips) ~= "table" then
        grips = {}
    end
    local canHold = {}
    for _, slot in ipairs(grips) do
        canHold[slot] = true
    end
    return canHold
end

local function entryName(item, layers)
    local name = item and item:getDisplayName() or ""
    if layers then
        for _, label in ipairs(SF._tagLabels(item)) do
            name = name .. " (" .. label .. ")"
        end
    end
    return name
end

-- Whether the slot holds the entry's item now. A layered entry is one item, so only that item counts as held;
-- others go by type.
local function holdsEntry(c, held, item, key, layers)
    if layers then
        return held.live and held.item == item
    end
    return held.live and SF.itemKey(held.item) == key and not hasLayerEntry(c.character, held.item)
end

-- The styles for the item (key) in a slot, in registration order.
local function gripEntries(c, slot, key, holdsIt)
    local active = holdsIt and SF.getActiveStyle(c.character, slot) or nil
    local entries = {}
    for _, styleId in ipairs(order) do
        local style = styles[styleId]
        if style.slot == slot and style.accepts[key] then
            entries[#entries + 1] = {
                style = style,
                known = knownBy(style, c.character),
                enabled = not c.mine.disabled[styleId],
                picked = c.mine.picks[slot][key] == styleId,
                active = active == style,
                fits = holdsIt and fitsSlot(style, c.character, c.loadout) or false,
            }
        end
    end
    return entries
end

local function addGrips(c, entry, canHold)
    local item, key, layers = entry.item, entry.key, entry.layers
    for _, slot in ipairs(SF.SLOTS) do
        local holdsIt = holdsEntry(c, c.loadout.slots[slot], item, key, layers)
        if canHold[slot] or holdsIt then
            local entries = gripEntries(c, slot, key, holdsIt)
            if holdsIt and (key ~= "empty" or #entries > 0) then
                entry.held[slot] = true
            end
            entry.grips[#entry.grips + 1] = { slot = slot, held = holdsIt, entries = entries }
        end
    end
end

-- Adds the item's entry to the catalogue c, once per id, if it can be held anywhere.
local function addEntry(c, item)
    local key = SF.itemKey(item)
    local layers = SF._layerEntries and SF._layerEntries(c.character, item) or nil
    local id = layers and (key .. "#" .. tostring(item:getID())) or key
    if c.seen[id] then
        return
    end
    c.seen[id] = true
    local canHold = holdableSlots(item)
    local entry = { key = key, id = id, item = item, held = {}, grips = {}, name = entryName(item, layers),
        layers = layers }
    addGrips(c, entry, canHold)
    if #entry.grips > 0 then
        local held = false
        for _ in pairs(entry.held) do
            held = true
        end
        c.rank[entry] = held and (#c.list + 1) or (key == "empty" and 1000) or 2000
        c.list[#c.list + 1] = entry
    end
end

local function catalogue(character, loadout)
    loadout = loadout or Loadout.take(character)
    local c = { character = character, loadout = loadout, mine = choices(character), seen = {}, list = {},
        rank = {} }
    local function add(item)
        addEntry(c, item)
    end
    for _, slot in ipairs(SF.SLOTS) do
        local held = loadout.slots[slot]
        if held.live then
            add(held.item)
        end
    end
    add(nil)
    walkInventory(character:getInventory(), add, 1)
    local list, rank = c.list, c.rank
    table.sort(list, function(a, b)
        if rank[a] ~= rank[b] then
            return rank[a] < rank[b]
        end
        return a.name < b.name
    end)
    return list
end

-- onStyleChanged(fn(character, slot, newStyle, oldStyle, loadout)): called for each slot whose style changes.
local function onStyleChanged(fn)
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

-- The slots whose style changes: { slot, old, new }, in SF.SLOTS order.
local function changesFor(state, picks)
    local changes = {}
    for _, slot in ipairs(SF.SLOTS) do
        local old = state.active[slot] and styles[state.active[slot]] or nil
        local new = picks[slot]
        if old ~= new then
            changes[#changes + 1] = { slot = slot, old = old, new = new }
        end
    end
    return changes
end

local function deactivateAll(character, changes)
    for _, change in ipairs(changes) do
        if change.old and change.old.onDeactivate then
            call(change.old, "onDeactivate", change.old.onDeactivate, character, change.slot)
        end
    end
end

local function activateAll(character, changes, loadout)
    for _, change in ipairs(changes) do
        if change.new and change.new.onActivate then
            call(change.new, "onActivate", change.new.onActivate, character, change.slot,
                loadout.slots[change.slot].item, loadout)
        end
    end
end

local function notify(character, changes, loadout)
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

-- Switches each slot's style: every outgoing style's onDeactivate first (so a slot giving way is cleared before
-- another takes over), then the variables, then every incoming style's onActivate, then the listeners.
local function activate(character, state, picks, loadout)
    local changes = changesFor(state, picks)
    if #changes == 0 then
        return
    end
    deactivateAll(character, changes)
    for _, change in ipairs(changes) do
        state.active[change.slot] = change.new and change.new.id or nil
    end
    setVariables(character, state.active)
    activateAll(character, changes, loadout)
    notify(character, changes, loadout)
end

-- update: re-resolves a local player's slots if the loadout changed (or something marked it dirty). Called by the
-- client's per-player update; `force` re-resolves regardless.
local function update(character, force)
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
local function refresh(character)
    SF.update(character, true)
end

-- reset: forgets a local player's active styles without calling onDeactivate (the character is gone: death, a new
-- character in the same slot).
local function reset(character)
    if isLocal(character) then
        players[character:getPlayerNum()] = nil
    end
end

-- Marks a local player for re-resolving on their next update (an equip event, say).
local function markDirty(character)
    local state = stateOf(character)
    if state then
        state.dirty = true
    end
end

-- Initial values for the variables, so AnimSet conditions never read an unset one.
local function initVariables(character)
    setVariables(character, {})
    character:setVariable(SF.VARIABLES.move, "")
    character:setVariable(SF.VARIABLES.heavy, false)
    for _, slot in ipairs(SF.SLOTS) do
        character:setVariable(SF.VARIABLES[slot .. "Layer"], "")
    end
end

-- setup(sf, deps): takes SF_API.lua's SF and deps = { styles, order, listeners, players (its registry and player
-- state tables, shared, not copied), choices, call, trace (its helpers) }, and puts the selector's functions on SF.
function Selection.setup(sf, deps)
    SF = sf
    styles, order, listeners, players = deps.styles, deps.order, deps.listeners, deps.players
    choices, call, trace = deps.choices, deps.call, deps.trace
    SF.getCandidates = getCandidates
    SF.pick = pick
    SF.getLoadout = getLoadout
    SF.getActiveStyle = getActiveStyle
    SF.getActiveStyles = getActiveStyles
    SF.describe = describe
    SF.gripsFor = gripsFor
    SF.catalogue = catalogue
    SF.onStyleChanged = onStyleChanged
    SF.update = update
    SF.refresh = refresh
    SF.reset = reset
    SF.markDirty = markDirty
    SF.initVariables = initVariables
    return Selection
end

return Selection
