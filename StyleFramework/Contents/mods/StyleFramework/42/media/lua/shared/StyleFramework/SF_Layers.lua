-- Tags and layers.
--
--   local SF = require "StyleFramework/SF_Layers"
--
-- A tag marks single items, not item types: "this crowbar is enchanted". A mod registers the tag and the test that
-- reads it (usually the item's modData, which the mod sets and syncs):
--
--   SF.registerTag("mymod:focus", {
--       test = function(item) return item:getModData().MyModFocus == true end,
--       label = "UI_MyMod_Tag_Focus",   -- translation key (or plain text), shown after the item's name
--   })
--
-- A layer adds to an item on top of whatever style it's fighting with (or the game's own behavior, with none): a
-- Fire layer on a focus keeps its style, and adds fire to its hits. A player chooses one layer (SF.chooseLayer),
-- and it applies to whatever they hold that the layer accepts, across the whole chain: hold a focus and the chosen
-- school is on it; hold anything it doesn't accept and no layer is.
--
--   SF.registerLayer{
--       id = "mymod_fire",              -- unique; prefix it with your mod's
--       items = { "tag:mymod:focus" },  -- required: what the layer can be assigned to, as explicit as a style's:
--                                       -- full types ("Base.Katana") and tags ("tag:<id>"). SF.acceptLayerItems
--                                       -- adds more from other mods
--       name = "UI_MyMod_Layer_Fire",   -- translation key (or plain text)
--       description = "UI_MyMod_Layer_Fire_Desc", -- optional
--       known = function(character) return true end, -- optional; false hides the layer and stops its effects
--       onHit = function(character, target, info) end, -- optional: the item hit a character (a zombie, a player),
--                                       -- melee or a bullet. info = { weapon, damage, slot, heavy } (heavy:
--                                       -- heavy attacks were on, SF.isHeavyMode). Runs on the tick
--                                       -- after the hit, once the game has applied its own hit and reaction (so a
--                                       -- stagger or knockdown set here isn't overwritten). Runs where the game
--                                       -- decided the hit: the attacker's client, or the server (as it may for a
--                                       -- gun). Send what changes the world through SF.runEffect (SF_Effects.lua),
--                                       -- which works from either
--   }
--
-- An item's skill: the game skill (perk) its hits train, for a layer whose effects grow with it:
--
--   SF.getItemSkills(item)            -- the perks: Aiming for a gun; Axe, Blunt, Spear, LongBlade, SmallBlade or
--                                     -- SmallBlunt for a melee weapon, by its categories; {} for anything else
--   SF.getItemSkillLevel(character, item) -- the character's level in it (the highest, for several), 0 with none
--   SF.setItemSkills(fullType, perks) -- sets a type's skills, for an item the game's categories don't cover
--   SF.addItemSkill(fullType, perkName) -- one more skill that counts for a type, beside its own, by its name in Perks
--
-- The animation variables SFPrimaryLayer, SFSecondaryLayer and SFBothLayer hold the layer id of the item in each
-- live slot ("" with none), so a layer's AnimSet nodes can add or swap clips for a style's moves (with SFMove and the
-- slot's style variable). The multiplayer relay sends them with the styles.
local SF = require "StyleFramework/SF_API"

local tags, tagOrder = {}, {}  -- id -> { id, test, label }
local layers, layerOrder = {}, {}
local pendingItems = {}        -- layer id -> keys accepted before it registered
local TAG_PATTERN = "^[%w_%.:%-]+$"

local function warn(message)
    print("[StyleFramework] " .. message)
end

-- Registers a tag. A test that errors counts as "not tagged", and is reported once.
function SF.registerTag(id, definition)
    if type(id) ~= "string" or not id:find(TAG_PATTERN) then
        error("StyleFramework.registerTag: id must be letters, digits, _ . : -", 2)
    end
    if tags[id] then
        error("StyleFramework.registerTag: a tag '" .. id .. "' is already registered", 2)
    end
    if type(definition) ~= "table" or type(definition.test) ~= "function" then
        error("StyleFramework.registerTag(" .. id .. "): expected { test = function(item), label = ... }", 2)
    end
    tags[id] = { id = id, test = definition.test, label = definition.label }
    tagOrder[#tagOrder + 1] = id
end

function SF.getTag(id)
    return tags[id]
end

-- hasTag(item, id): whether the tag's test says the item has it.
function SF.hasTag(item, id)
    local tag = tags[id]
    if not item or not tag then
        return false
    end
    local ok, result = pcall(tag.test, item)
    if not ok then
        if not tag.failed then
            tag.failed = true
            warn("tag " .. id .. "'s test failed: " .. tostring(result))
        end
        return false
    end
    return result == true
end

-- getItemTags(item): the ids of the tags the item has, in registration order.
function SF.getItemTags(item)
    local list = {}
    for _, id in ipairs(tagOrder) do
        if SF.hasTag(item, id) then
            list[#list + 1] = id
        end
    end
    return list
end

-- Item skills -------------------------------------------------------------------------------------------------

-- Melee categories and the skill each trains, as the game's own XP (XpUpdate.lua) gives them.
local MELEE_SKILLS = { { "AXE", "Axe" }, { "BLUNT", "Blunt" }, { "SPEAR", "Spear" }, { "LONG_BLADE", "LongBlade" },
    { "SMALL_BLADE", "SmallBlade" }, { "SMALL_BLUNT", "SmallBlunt" } }
local itemSkills = {} -- fullType -> { perk, ... }
local addedSkills = {} -- fullType -> { the name of a perk, ... }

function SF.setItemSkills(fullType, perks)
    itemSkills[fullType] = perks
end

-- By name, for a mod's own skill may not be there yet as its Lua loads.
function SF.addItemSkill(fullType, perkName)
    if type(fullType) ~= "string" or type(perkName) ~= "string" then
        error("StyleFramework.addItemSkill: expected a full type and the name of a perk", 2)
    end
    local added = addedSkills[fullType] or {}
    addedSkills[fullType] = added
    for _, name in ipairs(added) do
        if name == perkName then return end
    end
    added[#added + 1] = perkName
end

local function ownSkills(item)
    local set = itemSkills[item:getFullType()]
    if set then
        return set
    end
    if not instanceof(item, "HandWeapon") or not Perks then
        return {}
    end
    if item:isRanged() then
        return { Perks.Aiming }
    end
    local perks = {}
    local script = item:getScriptItem()
    for _, pair in ipairs(MELEE_SKILLS) do
        local category = WeaponCategory and WeaponCategory[pair[1]]
        if category and Perks[pair[2]] and script and script:containsWeaponCategory(category) then
            perks[#perks + 1] = Perks[pair[2]]
        end
    end
    return perks
end

function SF.getItemSkills(item)
    if not item then
        return {}
    end
    local own, added = ownSkills(item), addedSkills[item:getFullType()]
    if not added then
        return own
    end
    local perks = {}
    for i, perk in ipairs(own) do
        perks[i] = perk
    end
    for _, name in ipairs(added) do
        perks[#perks + 1] = Perks and Perks[name] or nil
    end
    return perks
end

function SF.getItemSkillLevel(character, item)
    local best = 0
    if not character then
        return best
    end
    for _, perk in ipairs(SF.getItemSkills(item)) do
        local ok, level = pcall(character.getPerkLevel, character, perk)
        if ok and type(level) == "number" and level > best then
            best = level
        end
    end
    return best
end

-- Layers ------------------------------------------------------------------------------------------------------

local function checkItems(items)
    if type(items) ~= "table" or #items == 0 then
        return "items must be a non-empty list of full types (\"Base.Katana\") or tags (\"tag:<id>\")"
    end
    for i, key in ipairs(items) do
        local ok = type(key) == "string" and (key:find("^[^%.%s]+%.[^%.%s]+$") or
            (key:sub(1, 4) == "tag:" and key:sub(5):find(TAG_PATTERN)))
        if not ok then
            return "items[" .. i .. "] must be a full type (\"Module.Type\") or a tag (\"tag:<id>\"), not " ..
                tostring(key)
        end
    end
    return nil
end

function SF.registerLayer(definition)
    if type(definition) ~= "table" then
        error("StyleFramework.registerLayer: expected a table", 2)
    end
    local id = definition.id
    if type(id) ~= "string" or not id:find("^[%w_%.%-]+$") or #id > 64 then
        error("StyleFramework.registerLayer: id must be letters, digits, _ . - (at most 64)", 2)
    end
    if layers[id] then
        error("StyleFramework.registerLayer: a layer '" .. id .. "' is already registered", 2)
    end
    local problem = checkItems(definition.items)
    if problem then
        error("StyleFramework.registerLayer(" .. id .. "): " .. problem, 2)
    end
    for _, field in ipairs({ "known", "onHit" }) do
        if definition[field] ~= nil and type(definition[field]) ~= "function" then
            error("StyleFramework.registerLayer(" .. id .. "): " .. field .. " must be a function", 2)
        end
    end
    local layer = {}
    for key, value in pairs(definition) do
        layer[key] = value
    end
    layer.name = layer.name or id
    layer.items = nil
    layer.accepts = {}
    for _, key in ipairs(definition.items) do
        layer.accepts[key] = true
    end
    for _, key in ipairs(pendingItems[id] or {}) do
        layer.accepts[key] = true
    end
    pendingItems[id] = nil
    layers[id] = layer
    layerOrder[#layerOrder + 1] = id
    return layer
end

function SF.getLayer(id)
    return layers[id]
end

-- All layers, in registration order.
function SF.getLayers()
    local list = {}
    for _, id in ipairs(layerOrder) do
        list[#list + 1] = layers[id]
    end
    return list
end

-- acceptLayerItems(id, items): adds full types or tags to a layer, from another mod. Works before it registers.
function SF.acceptLayerItems(id, items)
    if type(id) ~= "string" or id == "" then
        error("StyleFramework.acceptLayerItems: expected a layer id", 2)
    end
    local problem = checkItems(items)
    if problem then
        error("StyleFramework.acceptLayerItems(" .. id .. "): " .. problem, 2)
    end
    local layer = layers[id]
    for _, key in ipairs(items) do
        if layer then
            layer.accepts[key] = true
        else
            pendingItems[id] = pendingItems[id] or {}
            table.insert(pendingItems[id], key)
        end
    end
end

-- layerAccepts(id, item): whether the layer can be assigned to the item (its type, or one of its tags).
function SF.layerAccepts(id, item)
    local layer = layers[id]
    if not layer or not item then
        return false
    end
    if layer.accepts[item:getFullType()] then
        return true
    end
    for _, tag in ipairs(SF.getItemTags(item)) do
        if layer.accepts["tag:" .. tag] then
            return true
        end
    end
    return false
end

local function knownBy(layer, character)
    if not layer.known then
        return true
    end
    local ok, result = pcall(layer.known, character)
    if not ok then
        if not layer.failed then
            layer.failed = true
            warn("layer " .. layer.id .. "'s known failed: " .. tostring(result))
        end
        return false
    end
    return result ~= false
end
SF._layerKnown = knownBy

-- layersFor(item): the layers that accept the item, in registration order.
function SF.layersFor(item)
    local list = {}
    for _, id in ipairs(layerOrder) do
        if SF.layerAccepts(id, item) then
            list[#list + 1] = layers[id]
        end
    end
    return list
end

-- The layer the player chose, as stored (whether or not it's loaded), or nil. On a server, the player's copy holds
-- what their client last sent.
function SF.getChosenLayerId(character)
    if not character then
        return nil
    end
    local id = SF._choices(character).layer
    return type(id) == "string" and id ~= "" and id or nil
end

-- getItemLayer(item, character): the layer on the item while the character holds it: their chosen layer, if
-- registered, known to them and accepting the item (an enchantment can be lost). Else nil.
function SF.getItemLayer(item, character)
    local id = SF.getChosenLayerId(character)
    local layer = id and layers[id]
    if not layer or not item or not SF.layerAccepts(id, item) or not knownBy(layer, character) then
        return nil
    end
    return layer
end

-- canChooseLayer(character, id): nil if the player can choose the layer (or nil, to clear it); else why not.
function SF.canChooseLayer(character, id)
    if id == nil then
        return nil
    end
    local layer = layers[id]
    if not layer then
        return "no layer " .. tostring(id)
    end
    if not knownBy(layer, character) then
        return "layer " .. id .. " isn't known"
    end
    return nil
end

-- canAssignLayer(character, item, id): as canChooseLayer, and the layer must accept the item.
function SF.canAssignLayer(character, item, id)
    if not item then
        return "no item"
    end
    if id ~= nil and layers[id] and not SF.layerAccepts(id, item) then
        return "layer " .. id .. " doesn't accept " .. item:getFullType()
    end
    return SF.canChooseLayer(character, id)
end

-- Sets the stored choice, here and now (the client, the server, or single player). For the relay; mods call
-- SF.chooseLayer.
function SF._storeLayer(character, id)
    SF._choices(character).layer = id
end

local chooseSender -- set by the client relay: sends the choice to the server in multiplayer

-- chooseLayer(character, id): makes id the player's layer (nil clears it). In multiplayer the client tells the
-- server, which checks it again and keeps it on its copy of the player; the client resends it when it joins.
-- Returns true, or false and why not.
function SF.chooseLayer(character, id)
    local problem = SF.canChooseLayer(character, id)
    if problem then
        return false, problem
    end
    SF._storeLayer(character, id)
    if isClient() and chooseSender then
        chooseSender(character, id)
    end
    return true
end

-- assignLayer(character, item, id): chooses the layer, checking it accepts the item first (the earlier per-item
-- call; the choice is the player's, for every item it accepts).
function SF.assignLayer(character, item, id)
    local problem = SF.canAssignLayer(character, item, id)
    if problem then
        return false, problem
    end
    return SF.chooseLayer(character, id)
end

function SF._setAssignSender(fn)
    chooseSender = fn
end

-- catalogue support (SF.catalogue): the layer rows for an item, or nil when no layer accepts it.
--   { assigned = id or nil, entries = { { layer, known, assigned } } }: assigned is the player's choice
function SF._layerEntries(character, item)
    if not item then
        return nil
    end
    local accepted = SF.layersFor(item)
    if #accepted == 0 then
        return nil
    end
    local assigned = SF.getChosenLayerId(character)
    local entries = {}
    for _, layer in ipairs(accepted) do
        entries[#entries + 1] = { layer = layer, known = knownBy(layer, character), assigned = assigned == layer.id }
    end
    return { assigned = assigned, entries = entries }
end

-- tagLabels(item): the labels of the item's tags, translated, for after its name.
function SF._tagLabels(item)
    local labels = {}
    for _, id in ipairs(SF.getItemTags(item)) do
        local label = tags[id].label
        if label and label ~= "" then
            labels[#labels + 1] = getTextOrNull(label) or label
        end
    end
    return labels
end

-- Per player update ---------------------------------------------------------------------------------------------

local shown = {} -- playerNum -> { slot = layer id }

-- getActiveLayers(character): { primary, secondary, both } layer ids ("" for none) of the items in the live slots.
function SF.getActiveLayers(character)
    local loadout = SF.getLoadout(character)
    local result = {}
    for _, slot in ipairs(SF.SLOTS) do
        local held = loadout.slots[slot]
        local layer = held.live and SF.getItemLayer(held.item, character) or nil
        result[slot] = layer and layer.id or ""
    end
    return result
end

-- layerTick(character): keeps the layer variables current (the client calls it every player update).
function SF.layerTick(character)
    if not (character and instanceof(character, "IsoPlayer") and character:isLocalPlayer()) then
        return
    end
    local num = character:getPlayerNum()
    local last = shown[num] or {}
    local now = SF.getActiveLayers(character)
    for _, slot in ipairs(SF.SLOTS) do
        if last[slot] ~= now[slot] then
            character:setVariable(SF.VARIABLES[slot .. "Layer"], now[slot])
        end
    end
    shown[num] = now
end

-- layerHit(character, target, weapon, damage): the game's OnWeaponHitCharacter, for a local attacker or, on a
-- server, any player. A shove isn't a hit with the item, and counts for nothing. The layer's onHit runs on the next
-- tick (SF.runLayerHits), after the game has finished the hit.
local queued = {}
function SF.layerHit(character, target, weapon, damage)
    if not (character and instanceof(character, "IsoPlayer")) or not weapon then
        return
    end
    if not character:isLocalPlayer() and not isServer() then
        return
    end
    if character.isDoShove and character:isDoShove() then
        return
    end
    local layer = SF.getItemLayer(weapon, character)
    if not layer or not layer.onHit then
        return
    end
    local loadout = SF.getLoadout(character)
    local slot = loadout.slots.both.live and "both" or "primary"
    queued[#queued + 1] = { layer = layer, character = character, target = target,
        info = { weapon = weapon, damage = damage, slot = slot,
            heavy = SF.isHeavyMode ~= nil and SF.isHeavyMode(character) == true } }
end

-- runLayerHits(): runs the hits queued since the last tick (every tick, on clients and the server).
function SF.runLayerHits()
    if #queued == 0 then
        return
    end
    local hits = queued
    queued = {}
    for _, hit in ipairs(hits) do
        local layer = hit.layer
        local ok, problem = pcall(layer.onHit, hit.character, hit.target, hit.info)
        if not ok and not layer.hitFailed then
            layer.hitFailed = true
            warn("layer " .. layer.id .. "'s onHit failed: " .. tostring(problem))
        end
    end
end
if Events and Events.OnTick then
    Events.OnTick.Add(SF.runLayerHits)
end

function SF.resetLayers(character)
    if character and instanceof(character, "IsoPlayer") and character:isLocalPlayer() then
        shown[character:getPlayerNum()] = nil
    end
end

return SF
