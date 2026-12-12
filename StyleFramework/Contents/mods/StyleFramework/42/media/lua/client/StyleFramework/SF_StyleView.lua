-- The Styles page's view model (SF_StylePage.lua requires this module): readView reads everything the page shows as
-- one view table, with a key that changes whenever any of it does, plus the small text helpers the page labels
-- things with. Everything is read through the public API; loading it only defines the functions.
local SF = require "StyleFramework/SF_API"

local View = {}

View.POSE_NAMES = { guard = "Guard", rest = "Rest", sneak = "Sneak", aim = "Aim", walk = "Walk",
    sneakWalk = "SneakWalk" }

-- The pose sections in the order the key lists them.
local POSE_ORDER = { "guard", "rest", "sneak", "walk", "sneakWalk", "aim" }

function View.tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local tr = View.tr

function View.slotLabel(slot)
    return getText("UI_SF_Slot_" .. slot)
end

function View.gripLabel(grip)
    local slot = grip and SF.GRIPS[grip]
    return slot and View.slotLabel(slot) or ""
end

function View.heldName(item)
    return item and item:getDisplayName() or getText("UI_SF_Empty")
end

-- What's held, as a pose is picked for it: "Staff + Librem", "Librem (off hand)", "Staff".
function View.holdName(loadout)
    local main, off = loadout.primary, loadout.secondary
    if off == nil or off == main then
        return View.heldName(main)
    elseif main == nil then
        return getText("UI_SF_Hold_Off", View.heldName(off))
    end
    return getText("UI_SF_Hold_Pair", View.heldName(main), View.heldName(off))
end

function View.stepLabel(step)
    if not step then
        return "?"
    end
    local group = tr(step.group)
    return group ~= "" and (tr(step.name) .. " (" .. group .. ")") or tr(step.name)
end

function View.sameSelection(a, b)
    return a ~= nil and b ~= nil and a.kind == b.kind and a.id == b.id
end

-- The items held now that a layer accepts (a focus), and the layers the player knows for them.
function View.schoolLayers(player, loadout)
    local seen, list = {}, {}
    for _, item in ipairs({ loadout.primary or false, loadout.secondary or false }) do
        if item then
            for _, layer in ipairs(SF.layersFor(item)) do
                if not seen[layer.id] and SF._layerKnown(layer, player) then
                    seen[layer.id] = true
                    list[#list + 1] = layer
                end
            end
        end
    end
    return list
end

-- The pose of every kind for a hold, each with whether the player picked it.
local function readPoses(player, hold)
    local poses = {}
    for kind, name in pairs(View.POSE_NAMES) do
        local pose, picked = SF["get" .. name .. "Pose"](player, hold)
        poses[kind] = { pose = pose, picked = picked }
    end
    return poses
end

-- SF[name](player) when that part of the API is loaded, else nil.
local function optional(name, player)
    local fn = SF[name]
    return fn and fn(player) or nil
end

-- The key's pose part: each pose's id (or "-") and whether it was picked, in POSE_ORDER.
local function addPoseParts(parts, poses)
    for _, kind in ipairs(POSE_ORDER) do
        local shown = poses[kind]
        parts[#parts + 1] = shown.pose and shown.pose.id or "-"
        parts[#parts + 1] = tostring(shown.picked)
    end
end

-- prefix .. each thing's id (layers, block and sneak abilities).
local function addIds(parts, prefix, list)
    for _, thing in ipairs(list) do
        parts[#parts + 1] = prefix .. thing.id
    end
end

-- Held items' (and empty primary hand's) bound ability slot state.
local function addItemSlotParts(parts, player, loadout)
    if not SF.getItemAbilitySlotCount or not loadout then
        return
    end
    if SF.ACTIVE_ABILITY_TARGET and SF.getItemAbilitySlotCount(SF.ACTIVE_ABILITY_TARGET, player) > 0 then
        parts[#parts + 1] = "A:" .. tostring(SF.getItemAbilitySlotId(SF.ACTIVE_ABILITY_TARGET, 1, player))
    end
    local seen = {}
    for _, item in ipairs({ loadout.primary or false, loadout.secondary or false }) do
        if item and not seen[item] then
            seen[item] = true
            local count = SF.getItemAbilitySlotCount(item, player)
            if count > 0 then
                local ids = {}
                for slot = 1, count do
                    ids[slot] = tostring(SF.getItemAbilitySlotId(item, slot, player))
                end
                parts[#parts + 1] = "I" .. count .. ":" .. table.concat(ids, ",")
            end
        end
    end
    if not loadout.primary and SF.EMPTY_HAND_ITEM then
        local count = SF.getItemAbilitySlotCount(SF.EMPTY_HAND_ITEM, player)
        if count > 0 then
            local ids = {}
            for slot = 1, count do
                ids[slot] = tostring(SF.getItemAbilitySlotId(SF.EMPTY_HAND_ITEM, slot, player))
            end
            parts[#parts + 1] = "E" .. count .. ":" .. table.concat(ids, ",")
        end
    end
end

-- A key that changes whenever anything in the view (or the hotkey / item-bound slots) does.
local function viewKey(player, view)
    local nextStep, heavyStyle = view.next, view.heavyStyle
    local parts = { view.loadout.signature, tostring(view.source), nextStep and nextStep.ref or "-" }
    addPoseParts(parts, view.poses)
    parts[#parts + 1] = tostring(view.chosen)
    parts[#parts + 1] = tostring(view.own)
    parts[#parts + 1] = tostring(view.chainName)
    parts[#parts + 1] = heavyStyle and heavyStyle.id or "-"
    parts[#parts + 1] = view.defaultChain and table.concat(view.defaultChain, ",") or "-"
    for _, step in ipairs(view.steps) do
        parts[#parts + 1] = step.ref
    end
    addIds(parts, "L", view.layers)
    parts[#parts + 1] = "B" .. tostring(view.blockPick)
    addIds(parts, "B", view.blocks)
    parts[#parts + 1] = "S" .. tostring(view.sneakPick)
    addIds(parts, "S", view.sneaks)
    for slot = 1, SF.ABILITY_SLOTS do
        parts[#parts + 1] = tostring(SF.getAbilitySlotId(player, slot))
    end
    addItemSlotParts(parts, player, view.loadout)
    return table.concat(parts, "|")
end

-- Reads everything the page shows, as a view table, and a key that changes whenever any of it does.
function View.readView(player)
    local loadout = SF.getLoadout(player)
    local weapon = loadout.primary
    local hold = SF.getHold(player)
    local steps, source = SF.getCombo(player)
    local view = {
        loadout = loadout, steps = steps or {}, source = source, heavyStyle = SF.heavyStyle(player),
        next = SF.getNextStep(player), weapon = weapon, poses = readPoses(player, hold),
        slots = SF.describe(player, loadout), own = SF.getChain(player) ~= nil, chainName = SF.getChainName(player),
        defaultChain = SF.defaultChain(player, weapon), hold = hold,
        holdName = View.holdName(loadout),
        layers = View.schoolLayers(player, loadout), chosen = SF.getChosenLayerId(player),
        blocks = SF.knownBlockAbilities(player), blockPick = SF.getGuardAbilityId(player),
        guardActive = SF.guardAbilityFor(player, SF.guardItem(player)),
        sneaks = optional("knownSneakAbilities", player) or {},
        sneakPick = optional("getSneakAbilityId", player),
        sneakActive = optional("sneakAbilityFor", player),
    }
    return view, viewKey(player, view)
end

-- Who gives the chain in use, from SF.getCombo's source: a style, a running technique, or (a mod's chain source) what's
-- held. Returns its name, and whether it's a style.
function View.chainGiver(view)
    local style = SF.getStyle(view.source)
    if style then
        return tr(style.name), true
    end
    local technique = string.match(view.source, "^technique:(.+)$")
    local ability = technique and SF.getAbility(technique)
    return ability and tr(ability.name) or view.holdName, false
end

-- The attack chain button's label: just the saved set's name, else a short source (the full text overruns the button).
function View.chainButtonLabel(view)
    if view.chainName then
        return view.chainName
    elseif view.source == "player" then
        return getText("UI_SF_ChainShort_Yours")
    elseif view.source then
        return (View.chainGiver(view))
    end
    return getText("UI_SF_None")
end

return View
