-- Per-item bound ability slots (1..SF.MAX_ITEM_ABILITY_SLOTS): moved from SF_Abilities.lua, which requires this
-- file and calls ItemAbilities.setup(SF, deps) once; mods use them through SF_Abilities.lua as before. Loading
-- this file alone defines nothing: setup puts the functions on SF and resets the provider registry.
--
-- Mods register capacity providers for items (e.g. Awakened artifacts), and bindings live on each item's modData
-- so they travel with the item and sync in multiplayer via syncItemModData on the server.
local ItemAbilities = {}

-- Set by ItemAbilities.setup: the framework and SF_Abilities.lua's registry and helpers.
local SF, abilities, log, call
local itemSlotProviders, itemSlotProviderOrder

-- The functions setup puts on SF.
local api = {}

-- Helpers ---------------------------------------------------------------------------------------------------------

local EMPTY_HAND_ITEM = "empty"
local ACTIVE_ABILITY_TARGET = "active"

local function isValidSlot(slot, maxSlot)
    return type(slot) == "number" and slot >= 1 and slot <= maxSlot and slot % 1 == 0
end

local function isEmptyHand(item)
    return item == EMPTY_HAND_ITEM
end

local function isActiveTarget(item)
    return item == ACTIVE_ABILITY_TARGET
end

local function hasModDataTable(obj)
    return obj ~= nil and type(obj.getModData) == "function" and type(obj:getModData()) == "table"
end

local function isSlottableAbility(character, id)
    if type(id) ~= "string" then
        return false
    end
    local ab = abilities[id]
    if not ab or ab.class == "block" or ab.class == "sneak" then
        return false
    end
    return SF.knowsAbility(character, id) == true
end

local function itemSlotData(item, create, character)
    local empty = isEmptyHand(item)
    local holder = empty and character or item
    if not hasModDataTable(holder) then
        return nil
    end
    local md = holder:getModData()
    if not md.SFAbilities then
        if not create then
            return nil
        end
        md.SFAbilities = {}
    end
    local field = empty and "emptyHandSlots" or "slots"
    if not md.SFAbilities[field] then
        if not create then
            return nil
        end
        md.SFAbilities[field] = {}
    end
    return md.SFAbilities[field]
end

local function syncCharacterData(character)
    if type(isServer) == "function" and isServer()
            and character and type(character.transmitModData) == "function" then
        character:transmitModData()
    end
end

local function syncItemSlots(character, item)
    if type(isServer) ~= "function" or not isServer() then
        return
    end
    if isEmptyHand(item) or isActiveTarget(item) then
        syncCharacterData(character)
    elseif type(syncItemModData) == "function" then
        syncItemModData(character, item)
    end
end

local function dedupItemSlot(slots, slot, id)
    local changed = false
    for i = 1, SF.MAX_ITEM_ABILITY_SLOTS do
        if i ~= slot and slots[i] == id then
            slots[i] = nil
            changed = true
        end
    end
    return changed
end

-- Public API (installed on SF by ItemAbilities.setup) -------------------------------------------------------------

-- registerItemAbilitySlots(id, provider): registers a capacity provider function(item, character) -> 0..55.
function api.registerItemAbilitySlots(id, provider)
    if type(id) ~= "string" or not id:find("^[%w_]+$") or #id > 48 then
        error("StyleFramework.registerItemAbilitySlots: id must be letters, digits and _ (at most 48)", 2)
    end
    if itemSlotProviders[id] then
        error("StyleFramework.registerItemAbilitySlots: provider '" .. id .. "' is already registered", 2)
    end
    if type(provider) ~= "function" then
        error("StyleFramework.registerItemAbilitySlots(" .. id .. "): expected provider function(item, character)", 2)
    end
    itemSlotProviders[id] = provider
    itemSlotProviderOrder[#itemSlotProviderOrder + 1] = id
    return provider
end

-- Number of bound ability slots an item currently provides (0..SF.MAX_ITEM_ABILITY_SLOTS).
function api.getItemAbilitySlotCount(item, character)
    if not item then
        return 0
    end
    local best = 0
    for _, id in ipairs(itemSlotProviderOrder) do
        local n = call(itemSlotProviders[id], item, character)
        if type(n) == "number" and n == n and n > 0 then
            local count = math.floor(n)
            if count > SF.MAX_ITEM_ABILITY_SLOTS then
                count = SF.MAX_ITEM_ABILITY_SLOTS
            end
            if count > best then
                best = count
            end
        end
    end
    return best
end

-- Shared active ability (stored on character modData; shared across empty hands, artifacts, photon sword, etc.).
function api.getActiveAbilityId(character)
    if not hasModDataTable(character) then
        return nil
    end
    local ab = character:getModData().SFAbilities
    return ab and ab.active or nil
end

function api.getActiveAbility(character)
    local id = SF.getActiveAbilityId(character)
    if id and isSlottableAbility(character, id) then
        return abilities[id]
    end
    return nil
end

function api.setActiveAbility(character, id)
    if not hasModDataTable(character) then
        return false
    end
    if id ~= nil and not isSlottableAbility(character, id) then
        return false
    end
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    local changed = md.SFAbilities.active ~= id
    md.SFAbilities.active = id
    if changed then
        syncCharacterData(character)
    end
    log("active_ability_set", { ability = tostring(id) })
    return true
end

function api.useActiveAbility(character)
    if not character then
        return false, "UI_SF_Ability_EmptySlot", "active"
    end
    local id = SF.getActiveAbilityId(character)
    if not id then
        return false, "UI_SF_Ability_EmptySlot", "active"
    end
    if not SF.getActiveAbility(character) then
        return false, "UI_SF_Ability_Unavailable"
    end
    return SF.useAbility(character, id)
end

-- Cycles the character's shared active ability to the next known slottable ability (wrapping around).
function api.cycleActiveAbility(character)
    if not hasModDataTable(character) or not SF.knownAbilities then
        return nil
    end
    local list = {}
    for _, ab in ipairs(SF.knownAbilities(character)) do
        if ab.class ~= "block" and ab.class ~= "sneak" then
            list[#list + 1] = ab
        end
    end
    if #list == 0 then
        return nil
    end
    local cur = SF.getActiveAbilityId(character)
    local nextIdx = 1
    for i, ab in ipairs(list) do
        if ab.id == cur then
            nextIdx = (i % #list) + 1
            break
        end
    end
    local chosen = list[nextIdx]
    SF.setActiveAbility(character, chosen.id)
    return chosen
end

-- The raw ability id bound in an item's slot (or empty hand / shared active target).
function api.getItemAbilitySlotId(item, slot, character)
    if isActiveTarget(item) then
        return slot == 1 and SF.getActiveAbilityId(character) or nil
    end
    if not isValidSlot(slot, SF.MAX_ITEM_ABILITY_SLOTS) then
        return nil
    end
    local slots = itemSlotData(item, false, character)
    return slots and slots[slot] or nil
end

-- The ability bound in an item's slot, if within the item's capacity, registered, known, and slottable.
function api.getItemAbilitySlot(character, item, slot)
    if isActiveTarget(item) then
        return slot == 1 and SF.getActiveAbility(character) or nil
    end
    if not isValidSlot(slot, SF.getItemAbilitySlotCount(item, character)) then
        return nil
    end
    local id = SF.getItemAbilitySlotId(item, slot, character)
    if id and isSlottableAbility(character, id) then
        return abilities[id]
    end
    return nil
end

-- setItemAbilitySlot(character, item, slot, id): binds a known slottable ability to an item's slot (nil clears).
-- Deduplicates the ability within the same item and syncs modData on the server when changed.
function api.setItemAbilitySlot(character, item, slot, id)
    if isActiveTarget(item) then
        if slot ~= 1 or SF.getItemAbilitySlotCount(item, character) < 1 then
            return false
        end
        return SF.setActiveAbility(character, id)
    end
    if not character or not item then
        return false
    end
    if not isValidSlot(slot, SF.getItemAbilitySlotCount(item, character)) then
        return false
    end
    if id ~= nil and not isSlottableAbility(character, id) then
        return false
    end
    local slots = itemSlotData(item, id ~= nil, character)
    if not slots then
        local holder = isEmptyHand(item) and character or item
        if id == nil and hasModDataTable(holder) then
            log("item_ability_slotted", { ability = "nil", slot = slot })
            return true
        end
        return false
    end
    local deduped = id ~= nil and dedupItemSlot(slots, slot, id)
    local changed = slots[slot] ~= id or deduped
    slots[slot] = id
    if changed then
        syncItemSlots(character, item)
    end
    log("item_ability_slotted", { ability = tostring(id), slot = slot })
    return true
end

-- useItemAbilitySlot(character, item, slot): uses what's bound in an item's slot. Returns as SF.useAbility does.
function api.useItemAbilitySlot(character, item, slot)
    if isActiveTarget(item) then
        return SF.useActiveAbility(character)
    end
    local count = item and SF.getItemAbilitySlotCount(item, character) or 0
    if not character or not item or not isValidSlot(slot, count) then
        return false, "UI_SF_Ability_EmptySlot", tostring(slot)
    end
    local id = SF.getItemAbilitySlotId(item, slot, character)
    if not id then
        return false, "UI_SF_Ability_EmptySlot", tostring(slot)
    end
    if not SF.getItemAbilitySlot(character, item, slot) then
        return false, "UI_SF_Ability_Unavailable"
    end
    return SF.useAbility(character, id)
end

-- Puts the functions above on sf with a fresh provider registry.
-- deps: SF_Abilities.lua's { abilities (id -> ability), log(event, fields), call(fn, ...) }.
function ItemAbilities.setup(sf, deps)
    SF, abilities, log, call = sf, deps.abilities, deps.log, deps.call
    itemSlotProviders, itemSlotProviderOrder = {}, {}
    SF.EMPTY_HAND_ITEM = EMPTY_HAND_ITEM
    SF.ACTIVE_ABILITY_TARGET = ACTIVE_ABILITY_TARGET
    for name, fn in pairs(api) do
        SF[name] = fn
    end
end

return ItemAbilities
