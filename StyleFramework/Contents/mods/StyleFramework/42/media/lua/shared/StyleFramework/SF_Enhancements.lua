-- Progression tracks and ability/item enhancements (open registries; no closed lists).
--
--   local SF = require "StyleFramework/SF_Enhancements"

local SF = require "StyleFramework/SF_API"

local Enhancements = {}
local ProgressionTracks = {}
local progressionListeners = {}

SF.Enhancements = Enhancements
SF.ProgressionTracks = ProgressionTracks

local function trace(msg)
    if SF.trace then
        print("[StyleFramework] enhancements: " .. msg)
    end
end

local function get_progression_data(character, create)
    if not character or type(character.getModData) ~= "function" then
        return nil
    end
    local modData = character:getModData()
    if not modData then
        return nil
    end
    if not modData.StyleFramework then
        if not create then return nil end
        modData.StyleFramework = {}
    end
    if not modData.StyleFramework.progression then
        if not create then return nil end
        modData.StyleFramework.progression = {}
    end
    return modData.StyleFramework.progression
end

local function matches_target(target, trackId)
    if type(target) == "table" then
        for _, t in ipairs(target) do
            if t == trackId then
                return true
            end
        end
        return false
    end
    return target == trackId
end

local function count_unlocked(points, thresholds)
    local count = 0
    for i, t in ipairs(thresholds) do
        if points >= t then
            count = i
        else
            break
        end
    end
    return count
end

local function triggerProgressionChanged(character, trackId)
    for _, fn in ipairs(progressionListeners) do
        local ok, err = pcall(fn, character, trackId)
        if not ok then
            print("[StyleFramework] enhancements listener failed: " .. tostring(err))
        end
    end
end

-- Enhancements
function SF.registerEnhancement(def)
    assert(type(def) == "table", "Enhancement definition must be a table")
    assert(def.id, "Enhancement must have an id")
    assert(def.name, "Enhancement must have a name")
    assert(def.target, "Enhancement must have a target")
    Enhancements[def.id] = def
end

function SF.getEnhancement(id)
    return Enhancements[id]
end

function SF.getEnhancementsFor(trackId)
    local results = {}
    for id, def in pairs(Enhancements) do
        if matches_target(def.target, trackId) then
            table.insert(results, id)
        end
    end
    table.sort(results)
    return results
end

-- Progression Tracks
function SF.registerProgressionTrack(def)
    assert(type(def) == "table", "Progression track definition must be a table")
    assert(def.id, "Progression track must have an id")
    assert(type(def.thresholds) == "table", "Progression track must have thresholds")
    def.pointsPerUse = def.pointsPerUse or 1
    local sorted = {}
    for i = 1, #def.thresholds do
        table.insert(sorted, def.thresholds[i])
    end
    table.sort(sorted)
    def.thresholds = sorted
    ProgressionTracks[def.id] = def
end

function SF.getProgressionTrack(id)
    return ProgressionTracks[id]
end

function SF.findTracksForAbility(abilityId)
    local results = {}
    if not abilityId then return results end
    for id, def in pairs(ProgressionTracks) do
        if def.ability == abilityId then
            table.insert(results, id)
        end
    end
    table.sort(results)
    return results
end

function SF.findTracksForItem(item)
    local results = {}
    if not item then return results end

    local item_key = nil
    if type(item) == "string" then
        item_key = item
    elseif type(item.getFullType) == "function" then
        item_key = SF.itemKey(item)
    end

    for id, def in pairs(ProgressionTracks) do
        local found = false
        if item_key and def.items then
            for _, it in ipairs(def.items) do
                if it == item_key then
                    found = true
                    break
                end
            end
        end

        if not found and type(item) ~= "string" and type(item.hasTag) == "function" and def.itemTags then
            for _, tag in ipairs(def.itemTags) do
                if item:hasTag(tag) then
                    found = true
                    break
                end
            end
        end

        if found then
            table.insert(results, id)
        end
    end
    table.sort(results)
    return results
end

function SF.addProgressionPoints(character, trackId, amount)
    local track = ProgressionTracks[trackId]
    if not track or not character then return nil, nil, nil end

    if amount == nil then
        amount = track.pointsPerUse or 1
    end

    local data = get_progression_data(character, true)
    if not data then return nil, nil, nil end
    if not data[trackId] then
        data[trackId] = { points = 0, equipped = {} }
    end
    local state = data[trackId]

    if type(amount) ~= "number" or amount <= 0 then
        return state.points, count_unlocked(state.points, track.thresholds), 0
    end

    local old_points = state.points
    state.points = state.points + amount

    local old_unlocked = count_unlocked(old_points, track.thresholds)
    local new_unlocked = count_unlocked(state.points, track.thresholds)
    local newly_unlocked = new_unlocked - old_unlocked

    trace("track=" .. tostring(trackId) .. " points=" .. tostring(state.points)
        .. " unlocked=" .. tostring(new_unlocked))
    triggerProgressionChanged(character, trackId)
    return state.points, new_unlocked, newly_unlocked
end

function SF.getProgression(character, trackId)
    local track = ProgressionTracks[trackId]
    if not track then return nil end

    local data = get_progression_data(character, false)
    local state = data and data[trackId]
    local points = state and state.points or 0

    local unlocked_slots = count_unlocked(points, track.thresholds)
    local nextThreshold = track.thresholds[unlocked_slots + 1]
    local maxSlots = #track.thresholds

    return {
        points = points,
        unlockedSlots = unlocked_slots,
        maxSlots = maxSlots,
        nextThreshold = nextThreshold
    }
end

function SF.applyEnhancement(character, trackId, slotIndex, enhId)
    local data = get_progression_data(character, true)
    if not data then return false, "Character has no modData" end
    if not data[trackId] then
        data[trackId] = { points = 0, equipped = {} }
    end
    local state = data[trackId]

    if enhId then
        state.equipped[slotIndex] = enhId
    else
        state.equipped[slotIndex] = nil
    end
    trace("applyEnhancement track=" .. tostring(trackId) ..
        " slot=" .. tostring(slotIndex) .. " enh=" .. tostring(enhId or "nil"))
    triggerProgressionChanged(character, trackId)
    return true, nil
end

function SF.equipEnhancement(character, trackId, slotIndex, enhId)
    if not character then return false, "Character required" end

    local track = ProgressionTracks[trackId]
    if not track then return false, "Track not found" end

    local enh = Enhancements[enhId]
    if not enh then return false, "Enhancement not found" end

    if not matches_target(enh.target, trackId) then
        return false, "Enhancement does not match track"
    end

    local prog = SF.getProgression(character, trackId)
    if type(slotIndex) ~= "number" or math.floor(slotIndex) ~= slotIndex
        or slotIndex < 1 or slotIndex > prog.unlockedSlots then
        return false, "Slot not unlocked"
    end

    local data = get_progression_data(character, true)
    if not data then return false, "Character has no modData" end
    if not data[trackId] then
        data[trackId] = { points = 0, equipped = {} }
    end
    local state = data[trackId]

    if state.equipped[slotIndex] == enhId then
        return false, "Enhancement already equipped in this slot"
    end

    for _, e in pairs(state.equipped) do
        if e == enhId then
            return false, "Enhancement already equipped in this track"
        end
    end

    SF.applyEnhancement(character, trackId, slotIndex, enhId)

    if isClient() and SF.RelayClient then
        SF.RelayClient.sendEnhancementChange(character, trackId, slotIndex, enhId)
    end
    return true, nil
end

function SF.unequipEnhancement(character, trackId, slotIndex)
    local data = get_progression_data(character, false)
    local state = data and data[trackId]
    if not state or not state.equipped or not state.equipped[slotIndex] then
        return false, "Nothing equipped in this slot"
    end

    SF.applyEnhancement(character, trackId, slotIndex, nil)

    if isClient() and SF.RelayClient then
        SF.RelayClient.sendUnequipEnhancement(character, trackId, slotIndex)
    end
    return true, nil
end

function SF.getEquippedEnhancements(character, trackId)
    local data = get_progression_data(character, false)
    local state = data and data[trackId]
    if not state or not state.equipped then return {} end

    local slots = {}
    for k in pairs(state.equipped) do
        table.insert(slots, k)
    end
    table.sort(slots)

    local list = {}
    for _, k in ipairs(slots) do
        table.insert(list, state.equipped[k])
    end
    return list
end

function SF.hasEnhancement(character, trackId, enhId)
    local data = get_progression_data(character, false)
    local state = data and data[trackId]
    if not state or not state.equipped then return false end

    for _, e in pairs(state.equipped) do
        if e == enhId then
            return true
        end
    end
    return false
end

function SF.onProgressionChanged(fn)
    if type(fn) ~= "function" then return end
    table.insert(progressionListeners, fn)
end

return SF
