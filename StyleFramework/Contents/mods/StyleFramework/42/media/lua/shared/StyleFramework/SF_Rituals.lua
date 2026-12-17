-- Rituals: something the player builds in the world (a ritual site: a magic circle, a small shrine), then performs a
-- ritual at, picked from the rituals that site takes. A ritual costs offerings from the player's inventory, and the
-- site is used up (unless its registration or the sandbox says otherwise). What it gives is a boon (a timed benefit
-- on the performer) or a world action (the mod's perform function: a lasting zone, a banishing, anything).
-- Open registries, no closed lists: mods register their sites, rituals, boons and zone kinds.
--
--   local SF = require "StyleFramework/SF_Rituals"
--
--   SF.registerRitualSite("mymod_circle", {
--       name = "UI_MyMod_Circle",        -- translation key (or plain text)
--       description = "UI_MyMod_Circle_Desc",
--       colour = { 0.7, 0.5, 1.0 },
--       sprites = { "mymod_circle_01_0" }, spritePrefix = "mymod_circle_01_", -- the built object's tiles
--       consumed = true,                 -- the site is used up by a ritual (the default); a ritual may override
--       radius = 2.2,                    -- how near the player stands to use it (E or right-click)
--       tiles = 25,                      -- optional: a multi-tile site (one buildable of several tiles, the game's
--                                        -- sprite grid; a 5x5 circle is 25): usable from any of its tiles, only
--                                        -- whole, and used up whole
--       standInside = true,              -- optional: the performer stands in its middle (a circle), not beside it
--   })
--   SF.registerRitualSite("mymod_altar_rites", { shrine = "mymod_altar" }) -- rituals at a shrine of
--                                        -- SF.registerShrine: its window lists them (Rare rites); never used up
--   -- The buildable's entity script: component SpriteConfig { OnCreate = MyModCircle.OnCreate, ... } with
--   MyModCircle = { OnCreate = SF.ritualSiteOnCreate("mymod_circle") } -- tags the object, and leaves its square
--   -- walkable unless the site has blocks = true
--
--   SF.registerBoon("mymod_attuned", {
--       name = "UI_MyMod_Attuned", description = "UI_MyMod_Attuned_Desc", colour = { 0.6, 0.4, 1 },
--       stats = { cost = -25, cooldown = -20, power = 15 }, -- added to SF.getAbilityStat / SF.getTrackStat while
--                                        -- it lasts (cost and cooldown in percent, as enhancements)
--       abilities = { "mymod_spark" }, tracks = { "mymod_fire" }, masteries = { "mymod_magic" }, -- optional: only
--                                        -- these feel its stats (any of them); none: every ability
--       onApply = function(character, boon) end,  -- on each side that learns of it (boon: id, untilHours, power)
--       onTick = function(character, boon) end,   -- each game minute while it lasts, on each side
--       onRemove = function(character, boon) end, -- when it runs out or is cleared
--   })
--
--   SF.registerRitual("mymod_attunement", {
--       sites = { "mymod_circle" },      -- the sites that take it (or one id)
--       name = "UI_MyMod_Attunement", description = "UI_MyMod_Attunement_Desc", colour = { 0.6, 0.4, 1 },
--       known = function(character) return true end, -- optional: who may perform it (tomes, SF.hasMastery...)
--       available = function(character, site, object) return true end, -- optional: false, "UI_reason" refuses
--       offerings = {                    -- consumed from the inventory, bags included, never what's equipped
--           { type = "Base.Candle", count = 3 },
--           { tag = "base:sharpknife", count = 1, keep = true }, -- needed, not consumed
--           { types = { "Base.Salt", "Base.SeaSalt" }, count = 1, name = "UI_MyMod_Salt" },
--       },
--       castSeconds = 10,                -- the timed action's length
--       cooldownHours = 24,              -- game hours before this character may perform it again
--       boon = { id = "mymod_attuned", hours = 6 }, -- or boons = { {...}, ... }; power = n or function(character)
--       perform = function(character, ctx) end, -- optional, world side: the world action. ctx: site, object,
--                                        -- parts, x, y, z (the site's middle), data (flat: what show gets).
--                                        -- false, "UI_reason" refuses it: nothing
--                                        -- is consumed. Check first, act last
--       show = function(character, ctx) end, -- optional, every client, once it's done: the visuals (ctx: x, y, z,
--                                        -- data)
--       consumeSite = nil,               -- optional: true or false overrides the site's consumed
--   })
--
--   SF.canPerformRitual(character, ritualId, object)  true, or false and a reason key (and the missing offering)
--   SF.performRitual(character, ritualId, object)     the client's request (after the timed action): the server
--                       checks it all again, takes the offerings and the site, and runs it; every client shows it
--   SF.ritualsForSite(siteId, character)              the rituals a site takes (known ones only, with a character)
--   SF.ritualSiteParts(object) / SF.ritualSiteMiddle(object) a site's objects (all its tiles) / its middle x, y, z
--   SF.ritualSitesForShrine(shrineId)                 the sites that are that shrine's rituals
--   SF.ritualOfferingsStatus(character, ritualId)     { { offering, have, need, label }, ... }
--   SF.ritualCooldownLeft(character, ritualId)        game hours, 0 when ready
--   SF.grantBoon(character, id, hours, power)         world side: a boon outside rituals (scaled by the sandbox)
--   SF.hasBoon / SF.boonHoursLeft / SF.getActiveBoons / SF.clearBoon / SF.getBoonStat
--   SF.revealMapAround(character, x, y, radius)  world side: the character's map learns the squares around x, y
--                       (as a read map does); false where the game has no map to learn
--   A boon's stat "xp:<mastery id>" (percent) scales that mastery's XP while it lasts (SF.awardMastery)
--   SF.registerRitualZoneKind(id, { tick = function(zone) end }) -- world side, once a second while its middle
--                       -- square is loaded
--   SF.addRitualZone{ kind, x, y, z, radius, hours, data }      -- world side: a lasting area, kept in global
--                       -- mod data; SF.getRitualZones(), SF.ritualZonesAt(x, y, z), SF.removeRitualZone(id).
--                       -- Built-in kind: "sf_sanctuary" keeps zombies out of it
--
-- Where things happen: in single player all of it here; in multiplayer the client only asks (the effect
-- "sf:ritual", waitForServer), and the server checks the site at that square, range, knowledge, cooldown and
-- offerings, takes them, runs perform, grants the boons, removes the site, and answers through the effect's data
-- (ok, reason): every client runs show, and the performer's says how it went. Boons and cooldowns are kept on the
-- character where the world is kept, and the server sends the player's own client its copy (the relay's
-- "rituals" message, again on joining). Prepared for multiplayer but untested.
--
-- Sandbox options: RitualCooldownMultiplier, RitualBoonDurationMultiplier, RitualsConsumeSites.
local SF = require "StyleFramework/SF_API"
require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Progression"
require "StyleFramework/SF_Shrines"
local Match = require "StyleFramework/SF_Match"

local R = {}
SF._Rituals = R

R.EFFECT = "sf:ritual"
R.RANGE = 6             -- tiles from the site's square the performer may stand, on the server (a 5x5 circle)
R.SITE_RADIUS = 2.2     -- tiles, the default for finding a site to use
R.MAX_ID = 48
R.MAX_ZONE_RADIUS = 60
R.MAX_INVENTORY_DEPTH = 4
R.SITE_KEY = "SFRitualSite"           -- an object's mod data: the site it is
R.CHARACTER_KEY = "SFRituals"         -- a character's mod data: { cd = { id = hour }, boons = { id = {...} } }
R.ZONES_KEY = "StyleFrameworkRitualZones" -- global mod data: { next = n, zones = { id = zone } }
R.ZONE_TICK_MS = 1000
-- The data keys the framework owns in the effect; a ritual's perform may add its own beside them.
R.RESERVED = { ritual = true, x = true, y = true, z = true, ok = true, reason = true, missing = true,
    site = true, consumed = true, boon = true, hours = true, mx = true, my = true }

local sites, siteOrder = {}, {}
local shrineSites = {} -- shrine id -> { site ids }
local rituals, ritualOrder = {}, {}
local boons = {}
local zoneKinds = {}
local resultListeners = {}

local function log(event, fields)
    if SF._Abilities and SF._Abilities.log then
        SF._Abilities.log(event, fields)
    end
end

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        log("ritual_callback_failed", { error = a })
        return nil
    end
    return a, b
end

local function worldSide()
    return not (isClient and isClient())
end

local function onServer()
    return isServer and isServer()
end

local function nowHours()
    local gt = getGameTime and getGameTime()
    return gt and gt:getWorldAgeHours() or 0
end

local function sandbox(name, default)
    local vars = SandboxVars and SandboxVars.StyleFramework
    local value = vars and vars[name]
    if value == nil then
        return default
    end
    return value
end

local function text(key)
    if type(key) ~= "string" then
        return ""
    end
    local t = getTextOrNull and getTextOrNull(key)
    return t or key
end
R.text = text

local function setOf(list)
    if type(list) == "string" then
        list = { list }
    end
    if type(list) ~= "table" then
        return nil
    end
    local set, any = {}, false
    for _, v in ipairs(list) do
        if type(v) == "string" then
            set[v] = true
            any = true
        end
    end
    return any and set or nil
end

local function checkId(fn, id)
    if type(id) ~= "string" or id == "" or #id > R.MAX_ID then
        error("StyleFramework." .. fn .. ": the id must be a string of 1 to " .. R.MAX_ID .. " characters", 3)
    end
end

-- Sandbox ---------------------------------------------------------------------------------------------------------

function SF.ritualCooldownScale()
    return math.max(0, tonumber(sandbox("RitualCooldownMultiplier", 1)) or 1)
end

function SF.ritualBoonScale()
    return math.max(0, tonumber(sandbox("RitualBoonDurationMultiplier", 1)) or 1)
end

function SF.ritualsConsumeSites()
    return sandbox("RitualsConsumeSites", true) ~= false
end

-- Sites -----------------------------------------------------------------------------------------------------------

function SF.registerRitualSite(id, def)
    checkId("registerRitualSite", id)
    if type(def) ~= "table" then
        error("StyleFramework.registerRitualSite: expected (id, table)", 2)
    end
    local shrine = type(def.shrine) == "string" and def.shrine or nil
    if not sites[id] then
        siteOrder[#siteOrder + 1] = id
        if shrine then
            shrineSites[shrine] = shrineSites[shrine] or {}
            table.insert(shrineSites[shrine], id)
        end
    end
    local shrineDef = shrine and SF.getShrine and SF.getShrine(shrine)
    sites[id] = {
        id = id,
        shrine = shrine,
        name = def.name or (shrineDef and shrineDef.name) or id,
        description = def.description or "",
        colour = def.colour or { 0.75, 0.6, 1.0 },
        spriteSet = setOf(def.sprites) or {},
        spritePrefix = type(def.spritePrefix) == "string" and def.spritePrefix ~= "" and def.spritePrefix or nil,
        consumed = shrine == nil and def.consumed ~= false, -- a shrine is never used up
        blocks = def.blocks == true,
        radius = tonumber(def.radius) or R.SITE_RADIUS,
        tiles = math.max(1, math.floor(tonumber(def.tiles) or 1)),
        standInside = def.standInside == true,
    }
    log("ritual_site_registered", { id = id })
    return sites[id]
end

function SF.getRitualSite(id)
    return sites[id]
end

function SF.ritualSitesForShrine(shrineId)
    local out = {}
    for i, id in ipairs(shrineSites[shrineId] or {}) do
        out[i] = sites[id]
    end
    return out
end

function SF.getRitualSites()
    local out = {}
    for i, id in ipairs(siteOrder) do
        out[i] = sites[id]
    end
    return out
end

local function spriteNameOf(obj)
    local sprite = obj.getSprite and obj:getSprite()
    if sprite and sprite.getName then
        return sprite:getName()
    end
    return obj.getTextureName and obj:getTextureName() or nil
end

-- The site an object is: its mod data's tag (set as it was built), else by its tile, else a shrine's.
function SF.getRitualSiteForObject(obj)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then
        return nil
    end
    local hasData = obj.hasModData == nil or obj:hasModData()
    local data = hasData and obj.getModData and obj:getModData()
    local tagged = data and data[R.SITE_KEY]
    if tagged and sites[tagged] then
        return sites[tagged]
    end
    local name = spriteNameOf(obj)
    if type(name) ~= "string" then
        return nil
    end
    for _, id in ipairs(siteOrder) do
        local def = sites[id]
        if def.spriteSet[name] or (def.spritePrefix and name:sub(1, #def.spritePrefix) == def.spritePrefix) then
            return def
        end
    end
    local shrine = SF.getShrineForSprite and SF.getShrineForSprite(name)
    local ids = shrine and shrineSites[shrine.id]
    return ids and sites[ids[1]] or nil
end

-- All the objects of the site an object is part of: the game's sprite grid (a multi-tile buildable, placed as
-- one), or the object alone.
function SF.ritualSiteParts(obj)
    if not obj then
        return {}
    end
    local parts = {}
    if obj.hasSpriteGrid and obj:hasSpriteGrid() and ArrayList then
        local list = ArrayList.new()
        obj:getSpriteGridObjectsIncludingSelf(list)
        for i = 0, list:size() - 1 do
            parts[#parts + 1] = list:get(i)
        end
    end
    if #parts == 0 then
        parts[1] = obj
    end
    return parts
end

-- The middle of a site's tiles: x, y (the centre of the tiles), z.
function SF.ritualSiteMiddle(obj)
    local sx, sy, n, z = 0, 0, 0, nil
    for _, part in ipairs(SF.ritualSiteParts(obj)) do
        local square = part.getSquare and part:getSquare()
        if square then
            sx, sy, n = sx + square:getX() + 0.5, sy + square:getY() + 0.5, n + 1
            z = z or square:getZ()
        end
    end
    if n == 0 then
        return nil
    end
    return sx / n, sy / n, z
end

function SF.markRitualSite(obj, id)
    if not obj or not sites[id] or not obj.getModData then
        return false
    end
    obj:getModData()[R.SITE_KEY] = id
    return true
end

-- For a buildable's SpriteConfig OnCreate: tags the new object as the site, and keeps its square walkable.
function SF.ritualSiteOnCreate(id)
    return function(params)
        local obj = type(params) == "table" and (params.thumpable or params.object) or nil
        local def = sites[id]
        if not obj or not def then
            log("ritual_site_create_failed", { site = id, object = obj ~= nil })
            return
        end
        if not def.blocks and obj.setBlockAllTheSquare then
            obj:setBlockAllTheSquare(false)
        end
        SF.markRitualSite(obj, id)
        local square = obj.getSquare and obj:getSquare()
        log("ritual_site_built", { site = id, x = square and square:getX(), y = square and square:getY(),
            z = square and square:getZ() })
    end
end

local function eachObject(square, visit)
    local objects = square and square.getObjects and square:getObjects()
    for i = 0, (objects and objects:size() or 0) - 1 do
        local obj = objects:get(i)
        local def = SF.getRitualSiteForObject(obj)
        if def and visit(obj, def) then
            return obj, def
        end
    end
    return nil
end

-- The ritual site on the square at x, y, z that takes the ritual (any site, with no ritual).
function R.siteAt(x, y, z, ritual)
    local cell = getCell and getCell()
    local square = cell and cell:getGridSquare(x, y, z)
    return eachObject(square, function(_, def)
        return ritual == nil or ritual.siteSet[def.id] == true
    end)
end

-- The nearest ritual site within radius of a character, on their floor: object, site, distance. A shrine's
-- rituals are left to its own window unless withShrines.
function SF.findNearbyRitualSite(character, radius, withShrines)
    local cell = getCell and getCell()
    if not cell or not character then
        return nil
    end
    radius = tonumber(radius) or R.SITE_RADIUS
    local cx, cy, z = character:getX(), character:getY(), math.floor(character:getZ())
    local reach = math.ceil(radius)
    local best, bestDef, bestD = nil, nil, nil
    for dx = -reach, reach do
        for dy = -reach, reach do
            local square = cell:getGridSquare(math.floor(cx) + dx, math.floor(cy) + dy, z)
            if square then
                eachObject(square, function(obj, def)
                    local d = math.sqrt((square:getX() + 0.5 - cx) ^ 2 + (square:getY() + 0.5 - cy) ^ 2)
                    local fits = withShrines or not def.shrine
                    if fits and d <= math.max(radius, def.radius) and (not bestD or d < bestD) then
                        best, bestDef, bestD = obj, def, d
                    end
                    return false
                end)
            end
        end
    end
    return best, bestDef, bestD
end

-- Rituals ---------------------------------------------------------------------------------------------------------

local function offeringsOf(list)
    local out = {}
    for _, off in ipairs(type(list) == "table" and list or {}) do
        if type(off) == "table" and (type(off.type) == "string" or type(off.tag) == "string"
                or type(off.types) == "table") then
            out[#out + 1] = { type = off.type, tag = off.tag, types = setOf(off.types), name = off.name,
                count = math.max(1, math.floor(tonumber(off.count) or 1)), keep = off.keep == true }
        end
    end
    return out
end

local function boonGrantsOf(def)
    local list = def.boons or (def.boon and { def.boon }) or {}
    local out = {}
    for _, b in ipairs(list) do
        if type(b) == "table" and type(b.id) == "string" then
            out[#out + 1] = { id = b.id, hours = tonumber(b.hours) or 1, power = b.power }
        end
    end
    return out
end

function SF.registerRitual(id, def)
    checkId("registerRitual", id)
    if type(def) ~= "table" then
        error("StyleFramework.registerRitual: expected (id, table)", 2)
    end
    local siteSet = setOf(def.sites)
    if not siteSet then
        error("StyleFramework.registerRitual: " .. id .. " needs sites (a site id or a list of them)", 2)
    end
    if not rituals[id] then
        ritualOrder[#ritualOrder + 1] = id
    end
    local grants = boonGrantsOf(def)
    rituals[id] = {
        id = id,
        siteSet = siteSet,
        name = def.name or id,
        description = def.description or "",
        colour = def.colour,
        known = def.known,
        available = def.available,
        offerings = offeringsOf(def.offerings),
        castSeconds = math.max(0, tonumber(def.castSeconds) or 10),
        cooldownHours = math.max(0, tonumber(def.cooldownHours) or 0),
        boons = grants,
        perform = def.perform,
        show = def.show,
        consumeSite = def.consumeSite,
        kind = def.kind or (def.perform and "world" or "boon"),
    }
    log("ritual_registered", { id = id, offerings = #rituals[id].offerings, boons = #grants })
    return rituals[id]
end

function SF.getRitual(id)
    return rituals[id]
end

function SF.getRituals()
    local out = {}
    for i, id in ipairs(ritualOrder) do
        out[i] = rituals[id]
    end
    return out
end

local function knows(character, ritual)
    if ritual.known == nil then
        return true
    end
    return call(ritual.known, character) == true
end

function SF.ritualsForSite(siteId, character)
    local out = {}
    for _, id in ipairs(ritualOrder) do
        local ritual = rituals[id]
        if ritual.siteSet[siteId] and (character == nil or knows(character, ritual)) then
            out[#out + 1] = ritual
        end
    end
    return out
end

-- Character records -----------------------------------------------------------------------------------------------

local function record(character, create)
    local data = character and character.getModData and character:getModData()
    if not data then
        return nil
    end
    local r = data[R.CHARACTER_KEY]
    if type(r) ~= "table" then
        if not create then
            return nil
        end
        r = {}
        data[R.CHARACTER_KEY] = r
    end
    r.cd = type(r.cd) == "table" and r.cd or {}
    r.boons = type(r.boons) == "table" and r.boons or {}
    return r
end
R.record = record

function SF.ritualCooldownLeft(character, ritualId)
    local r = record(character, false)
    local untilH = r and tonumber(r.cd[ritualId])
    if not untilH then
        return 0
    end
    return math.max(0, untilH - nowHours())
end

-- Offerings -------------------------------------------------------------------------------------------------------

local function offeringMatches(off, item)
    local fullType = item.getFullType and item:getFullType()
    if off.type and fullType == off.type then
        return true
    end
    if off.types and fullType and off.types[fullType] then
        return true
    end
    return off.tag ~= nil and Match.itemHasTag(item, off.tag)
end

local function equipped(character, item)
    if character.isEquipped and character:isEquipped(item) then
        return true
    end
    return item == (character.getPrimaryHandItem and character:getPrimaryHandItem())
        or item == (character.getSecondaryHandItem and character:getSecondaryHandItem())
end

local function inventoryItems(character)
    local out = {}
    local function walk(container, depth)
        local items = container and container.getItems and container:getItems()
        if not items or depth > R.MAX_INVENTORY_DEPTH then
            return
        end
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            out[#out + 1] = item
            if instanceof(item, "InventoryContainer") and item.getInventory then
                walk(item:getInventory(), depth + 1)
            end
        end
    end
    walk(character.getInventory and character:getInventory(), 0)
    return out
end

-- Which items pay each offering: { { offering, items = {...} }, ... }, and the first one short (nil: all there).
local function planOfferings(character, ritual)
    local items = inventoryItems(character)
    local taken, plan, short = {}, {}, nil
    for _, off in ipairs(ritual.offerings) do
        local chosen = {}
        for _, item in ipairs(items) do
            if #chosen >= off.count then
                break
            end
            if not taken[item] and not equipped(character, item) and offeringMatches(off, item) then
                taken[item] = true
                chosen[#chosen + 1] = item
            end
        end
        plan[#plan + 1] = { offering = off, items = chosen }
        if #chosen < off.count and not short then
            short = off
        end
    end
    return plan, short
end

function R.offeringLabel(off)
    if off.name then
        return text(off.name)
    end
    if off.type then
        local script = getScriptManager and getScriptManager():FindItem(off.type)
        local name = script and script.getDisplayName and script:getDisplayName()
        return name or off.type:match("[^.]+$") or off.type
    end
    if off.types then
        local names = {}
        for fullType in pairs(off.types) do
            names[#names + 1] = fullType
        end
        table.sort(names)
        return table.concat(names, " / ")
    end
    return off.tag or "?"
end

function SF.ritualOfferingsStatus(character, ritualId)
    local ritual = rituals[ritualId]
    if not ritual or not character then
        return {}
    end
    local plan = planOfferings(character, ritual)
    local out = {}
    for i, entry in ipairs(plan) do
        out[i] = { offering = entry.offering, have = #entry.items, need = entry.offering.count,
            label = R.offeringLabel(entry.offering), keep = entry.offering.keep }
    end
    return out
end

local function consumeOfferings(plan)
    local count = 0
    for _, entry in ipairs(plan) do
        if not entry.offering.keep then
            for _, item in ipairs(entry.items) do
                local container = item.getContainer and item:getContainer()
                if container then
                    if container.DoRemoveItem then
                        container:DoRemoveItem(item)
                    elseif container.Remove then
                        container:Remove(item)
                    end
                    if onServer() and sendRemoveItemFromContainer then
                        pcall(sendRemoveItemFromContainer, container, item)
                    end
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- Checks ----------------------------------------------------------------------------------------------------------

-- true; or false, a reason key, and the offering short (for "missing").
function SF.canPerformRitual(character, ritualId, object)
    local ritual = rituals[ritualId]
    if not character or not ritual then
        return false, "UI_SF_Ritual_Unknown"
    end
    if character.isDead and character:isDead() then
        return false, "UI_SF_Ritual_Unknown"
    end
    local site = object and SF.getRitualSiteForObject(object)
    if not site or not ritual.siteSet[site.id] then
        return false, "UI_SF_Ritual_WrongSite"
    end
    if site.tiles > 1 and #SF.ritualSiteParts(object) < site.tiles then
        return false, "UI_SF_Ritual_Incomplete"
    end
    if not knows(character, ritual) then
        return false, "UI_SF_Ritual_NotKnown"
    end
    if SF.ritualCooldownLeft(character, ritualId) > 0 then
        return false, "UI_SF_Ritual_Cooldown"
    end
    local _, short = planOfferings(character, ritual)
    if short then
        return false, "UI_SF_Ritual_Missing", short
    end
    if ritual.available then
        local ok, reason = call(ritual.available, character, site, object)
        if ok ~= true then
            return false, type(reason) == "string" and reason or "UI_SF_Ritual_NotNow"
        end
    end
    return true
end

-- Boons -----------------------------------------------------------------------------------------------------------

function SF.registerBoon(id, def)
    checkId("registerBoon", id)
    if type(def) ~= "table" then
        error("StyleFramework.registerBoon: expected (id, table)", 2)
    end
    local stats = {}
    for k, v in pairs(type(def.stats) == "table" and def.stats or {}) do
        if type(k) == "string" and tonumber(v) then
            stats[k] = tonumber(v)
        end
    end
    boons[id] = { id = id, name = def.name or id, description = def.description or "", colour = def.colour,
        stats = stats, abilities = setOf(def.abilities), tracks = setOf(def.tracks),
        masteries = setOf(def.masteries), onApply = def.onApply, onTick = def.onTick, onRemove = def.onRemove }
    log("boon_registered", { id = id })
    return boons[id]
end

function SF.getBoon(id)
    return boons[id]
end

local function boonView(id, entry)
    return { id = id, untilHours = entry.untilH, power = entry.power or 1 }
end

local function active(entry)
    return type(entry) == "table" and tonumber(entry.untilH) ~= nil and entry.untilH > nowHours()
end

function SF.hasBoon(character, id)
    local r = record(character, false)
    return r ~= nil and active(r.boons[id])
end

function SF.boonHoursLeft(character, id)
    local r = record(character, false)
    local entry = r and r.boons[id]
    return active(entry) and entry.untilH - nowHours() or 0
end

-- { { id, untilHours, power, hoursLeft, def }, ... } in id order.
function SF.getActiveBoons(character)
    local r = record(character, false)
    local out = {}
    if not r then
        return out
    end
    local now = nowHours()
    for id, entry in pairs(r.boons) do
        if active(entry) then
            local view = boonView(id, entry)
            view.hoursLeft = entry.untilH - now
            view.def = boons[id]
            out[#out + 1] = view
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function touches(def, abilityId, trackId)
    if not def.abilities and not def.tracks and not def.masteries then
        return true
    end
    if trackId then
        return def.tracks ~= nil and def.tracks[trackId] == true
    end
    if not abilityId then
        return false
    end
    if def.abilities and def.abilities[abilityId] then
        return true
    end
    if def.tracks and SF.findTracksForAbility then
        for _, t in ipairs(SF.findTracksForAbility(abilityId)) do
            if def.tracks[t] then
                return true
            end
        end
    end
    if def.masteries and SF.masteryForAbility then
        local mastery = SF.masteryForAbility(abilityId)
        return mastery ~= nil and def.masteries[mastery] == true
    end
    return false
end

-- The sum of a stat over a character's live boons that touch the ability (or track; with neither, the boons
-- that touch everything), each times its power.
function SF.getBoonStat(character, stat, abilityId, trackId)
    local r = record(character, false)
    if not r then
        return 0
    end
    local total = 0
    for id, entry in pairs(r.boons) do
        local def = boons[id]
        local value = def and def.stats[stat]
        if value and active(entry) and touches(def, abilityId, trackId) then
            total = total + value * (tonumber(entry.power) or 1)
        end
    end
    return total
end

-- Boons count with enhancements wherever stats are read, so a framework cost and cooldown, and each mod's own
-- stats (power, pierce...), feel them with no change in the mods.
local enhancementAbilityStat = SF.getAbilityStat
local enhancementTrackStat = SF.getTrackStat
function SF.getAbilityStat(character, abilityId, stat)
    return enhancementAbilityStat(character, abilityId, stat) + SF.getBoonStat(character, stat, abilityId)
end
function SF.getTrackStat(character, trackId, stat)
    return enhancementTrackStat(character, trackId, stat) + SF.getBoonStat(character, stat, nil, trackId)
end

local function applied(character, id, entry)
    local def = boons[id]
    if def then
        call(def.onApply, character, boonView(id, entry))
    end
end

local function removed(character, id, entry)
    local def = boons[id]
    if def then
        call(def.onRemove, character, boonView(id, entry))
    end
end

-- The player's own client learns the world's record of them (MP).
local function send(character)
    if not onServer() or not sendServerCommand or not character or not character.getOnlineID then
        return
    end
    local r = record(character, false)
    if not r then
        return -- nothing kept: the client has nothing to learn
    end
    sendServerCommand(character, "StyleFramework", "rituals", { player = character:getOnlineID(), cd = r.cd,
        boons = r.boons })
end
R.send = send

-- World side: grants a boon for hours (times the sandbox's duration), refreshed to the later end if it's on.
function SF.grantBoon(character, id, hours, power)
    if not worldSide() or not character or not boons[id] then
        return nil
    end
    hours = (tonumber(hours) or 0) * SF.ritualBoonScale()
    if hours <= 0 then
        return nil
    end
    local r = record(character, true)
    local old = r.boons[id]
    local wasOn = active(old)
    local untilH = math.max(nowHours() + hours, wasOn and old.untilH or 0)
    local entry = { untilH = untilH, power = tonumber(power) or (wasOn and old.power) or 1 }
    r.boons[id] = entry
    if not wasOn then
        applied(character, id, entry)
    end
    log("boon_granted", { boon = id, hours = hours, power = entry.power, refreshed = wasOn })
    send(character)
    return untilH
end

function SF.clearBoon(character, id)
    local r = record(character, false)
    local entry = r and r.boons[id]
    if not entry then
        return false
    end
    r.boons[id] = nil
    if active(entry) then
        removed(character, id, entry)
    end
    log("boon_cleared", { boon = id })
    if worldSide() then
        send(character)
    end
    return true
end

-- Runs out what's over, ticks what isn't; each game minute, on each side, for the characters it keeps.
function R.tickBoons(character)
    local r = record(character, false)
    if not r then
        return
    end
    local over = {}
    for id, entry in pairs(r.boons) do
        if active(entry) then
            local def = boons[id]
            if def then
                call(def.onTick, character, boonView(id, entry))
            end
        else
            over[#over + 1] = id
        end
    end
    for _, id in ipairs(over) do
        local entry = r.boons[id]
        r.boons[id] = nil
        removed(character, id, entry)
        log("boon_ended", { boon = id })
    end
    local now, ready = nowHours(), {}
    for id, untilH in pairs(r.cd) do
        if tonumber(untilH) == nil or untilH <= now then
            ready[#ready + 1] = id
        end
    end
    for _, id in ipairs(ready) do
        r.cd[id] = nil
    end
end

-- The server's word on the player's own record, on their client: what's new is applied, what's gone removed.
function R.receive(character, args)
    if not character or type(args) ~= "table" then
        return false
    end
    local r = record(character, true)
    local old = r.boons
    local new = {}
    for id, entry in pairs(type(args.boons) == "table" and args.boons or {}) do
        if type(entry) == "table" and tonumber(entry.untilH) then
            new[id] = { untilH = tonumber(entry.untilH), power = tonumber(entry.power) or 1 }
        end
    end
    r.boons = new
    r.cd = {}
    for id, untilH in pairs(type(args.cd) == "table" and args.cd or {}) do
        if tonumber(untilH) then
            r.cd[id] = tonumber(untilH)
        end
    end
    for id, entry in pairs(new) do
        if active(entry) and not active(old[id]) then
            applied(character, id, entry)
        end
    end
    for id, entry in pairs(old) do
        if active(entry) and not active(new[id]) then
            removed(character, id, entry)
        end
    end
    return true
end

local function eachKeptCharacter(visit)
    if onServer() then
        local players = getOnlinePlayers and getOnlinePlayers()
        for i = 0, (players and players:size() or 0) - 1 do
            visit(players:get(i))
        end
        return
    end
    local count = getNumActivePlayers and getNumActivePlayers() or 1
    for i = 0, count - 1 do
        local p = getSpecificPlayer and getSpecificPlayer(i)
        if p and not p:isDead() then
            visit(p)
        end
    end
end

function R.everyOneMinute()
    eachKeptCharacter(R.tickBoons)
end

-- Zones -----------------------------------------------------------------------------------------------------------

local zoneCache = nil -- for the client (and tests) when there's no ModData

local function zoneStore()
    if ModData and ModData.getOrCreate then
        local store = ModData.getOrCreate(R.ZONES_KEY)
        store.zones = type(store.zones) == "table" and store.zones or {}
        store.next = tonumber(store.next) or 1
        return store
    end
    zoneCache = zoneCache or { zones = {}, next = 1 }
    return zoneCache
end
R.zoneStore = zoneStore
function R.resetZones()
    zoneCache = nil
end

local function transmitZones()
    if onServer() and ModData and ModData.transmit then
        ModData.transmit(R.ZONES_KEY)
    end
end

function SF.registerRitualZoneKind(id, def)
    checkId("registerRitualZoneKind", id)
    zoneKinds[id] = { id = id, tick = type(def) == "table" and def.tick or nil }
    return zoneKinds[id]
end

function SF.addRitualZone(def)
    if not worldSide() or type(def) ~= "table" or not zoneKinds[def.kind] then
        return nil
    end
    local x, y, z = tonumber(def.x), tonumber(def.y), tonumber(def.z) or 0
    local radius = math.min(R.MAX_ZONE_RADIUS, math.max(0, tonumber(def.radius) or 0))
    local hours = (tonumber(def.hours) or 0) * SF.ritualBoonScale()
    if not x or not y or radius <= 0 or hours <= 0 then
        return nil
    end
    local store = zoneStore()
    local id = "z" .. store.next
    store.next = store.next + 1
    local data = {}
    for k, v in pairs(type(def.data) == "table" and def.data or {}) do
        local t = type(v)
        if type(k) == "string" and (t == "number" or t == "boolean" or t == "string") then
            data[k] = v
        end
    end
    store.zones[id] = { id = id, kind = def.kind, x = x, y = y, z = math.floor(z), radius = radius,
        untilH = nowHours() + hours, owner = def.owner, data = data }
    log("ritual_zone_added", { zone = id, kind = def.kind, x = x, y = y, z = z, radius = radius, hours = hours })
    transmitZones()
    return id
end

function SF.removeRitualZone(id)
    local store = zoneStore()
    if not store.zones[id] then
        return false
    end
    store.zones[id] = nil
    log("ritual_zone_removed", { zone = id })
    transmitZones()
    return true
end

function SF.getRitualZones()
    local out = {}
    local now = nowHours()
    for _, zone in pairs(zoneStore().zones) do
        if zone.untilH > now then
            out[#out + 1] = zone
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

function SF.ritualZonesAt(x, y, z)
    local out = {}
    for _, zone in ipairs(SF.getRitualZones()) do
        if math.floor(z or 0) == zone.z and (x - zone.x) ^ 2 + (y - zone.y) ^ 2 <= zone.radius ^ 2 then
            out[#out + 1] = zone
        end
    end
    return out
end

local lastZoneTick = nil
function R.tickZones(force)
    if not worldSide() then
        return
    end
    local now = getTimestampMs()
    if not force and lastZoneTick and now - lastZoneTick < R.ZONE_TICK_MS then
        return
    end
    lastZoneTick = now
    local store = zoneStore()
    local hours = nowHours()
    local over = {}
    local cell = getCell and getCell()
    for id, zone in pairs(store.zones) do
        if zone.untilH <= hours then
            over[#over + 1] = id
        else
            local kind = zoneKinds[zone.kind]
            local loaded = cell and cell:getGridSquare(math.floor(zone.x), math.floor(zone.y), zone.z)
            if kind and kind.tick and loaded then
                call(kind.tick, zone)
            end
        end
    end
    for _, id in ipairs(over) do
        store.zones[id] = nil
        log("ritual_zone_ended", { zone = id })
    end
    if #over > 0 then
        transmitZones()
    end
end

SF.registerRitualZoneKind("sf_sanctuary", {
    tick = function(zone)
        local SH = SF._Shrines
        if SH and SH.repelZombiesAround then
            SH.repelZombiesAround(zone.x, zone.y, zone.z, zone.radius)
        end
    end,
})

-- World side: the character's map learns the squares within radius of x, y, as a read map does (ISReadABook).
function SF.revealMapAround(character, x, y, radius)
    radius = math.max(0, math.min(tonumber(radius) or 0, 1000))
    if not character or type(x) ~= "number" or type(y) ~= "number" or radius <= 0 or not worldSide() then
        return false
    end
    local x1, y1 = math.floor(x - radius), math.floor(y - radius)
    local x2, y2 = math.floor(x + radius), math.floor(y + radius)
    local ok
    if onServer() then
        ok = WorldMapVisitedServer ~= nil and pcall(function()
            WorldMapVisitedServer.getInstance():setKnownInSquares(character, x1, y1, x2, y2)
        end)
    else
        ok = WorldMapVisited ~= nil and pcall(function()
            WorldMapVisited.getInstance():setKnownInSquares(x1, y1, x2, y2)
        end)
    end
    log("ritual_map_revealed", { x = math.floor(x), y = math.floor(y), radius = radius, ok = ok == true })
    return ok == true
end

-- Performing ------------------------------------------------------------------------------------------------------

-- The world's side of a request (the effect's server): checks and runs it, answering in data. Returns true so
-- the performer always hears how it went; false only for a malformed request, which nobody shows.
function R.serverPerform(character, data)
    local ritual = type(data) == "table" and rituals[data.ritual]
    if not character or not ritual or type(data.x) ~= "number" or type(data.y) ~= "number" then
        return false
    end
    local x, y, z = math.floor(data.x), math.floor(data.y), math.floor(tonumber(data.z) or 0)
    data.ok, data.reason, data.missing = false, nil, nil
    local object, site = R.siteAt(x, y, z, ritual)
    local ok, reason, short = SF.canPerformRitual(character, ritual.id, object)
    if ok then
        local plan = planOfferings(character, ritual)
        local parts = SF.ritualSiteParts(object)
        local mx, my = SF.ritualSiteMiddle(object)
        local ctx = { site = site, object = object, parts = parts, x = mx or x + 0.5, y = my or y + 0.5, z = z,
            data = {} }
        if ritual.perform then
            local done, why = call(ritual.perform, character, ctx)
            if done == false then
                ok, reason = false, type(why) == "string" and why or "UI_SF_Ritual_NotNow"
            end
        end
        if ok then
            for k, v in pairs(ctx.data) do
                local t = type(v)
                if not R.RESERVED[k] and type(k) == "string"
                        and (t == "number" or t == "boolean" or (t == "string" and #v <= 64)) then
                    data[k] = v
                end
            end
            local taken = consumeOfferings(plan)
            for i, grant in ipairs(ritual.boons) do
                local power = grant.power
                if type(power) == "function" then
                    power = call(power, character)
                end
                local untilH = SF.grantBoon(character, grant.id, grant.hours, power)
                if i == 1 and untilH then
                    data.boon, data.hours = grant.id, untilH - nowHours()
                end
            end
            if ritual.cooldownHours > 0 and SF.ritualCooldownScale() > 0 then
                record(character, true).cd[ritual.id] = nowHours() + ritual.cooldownHours * SF.ritualCooldownScale()
            end
            local consume = ritual.consumeSite
            if consume == nil then
                consume = site.consumed
            end
            data.consumed = false
            if consume and SF.ritualsConsumeSites() then
                for _, part in ipairs(parts) do
                    local square = part.getSquare and part:getSquare()
                    if square then
                        square:transmitRemoveItemFromSquare(part)
                        data.consumed = true
                    end
                end
            end
            data.mx, data.my = ctx.x, ctx.y
            data.site = site.id
            data.ok = true
            send(character)
            log("ritual_performed", { ritual = ritual.id, site = site.id, x = x, y = y, z = z, offerings = taken,
                consumed = data.consumed })
        end
    end
    if not ok then
        data.reason = reason
        data.missing = short and R.offeringLabel(short):sub(1, 64) or nil
        log("ritual_refused", { ritual = ritual.id, reason = reason, x = x, y = y, z = z })
    end
    return true
end

local function say(character, good, message)
    if not character.isLocalPlayer or not character:isLocalPlayer() then
        return
    end
    if HaloTextHelper then
        if good then
            HaloTextHelper.addGoodText(character, message)
        else
            HaloTextHelper.addBadText(character, message)
        end
    end
end

-- Every client: the ritual's show once done, and the performer's own word on how it went.
function R.show(character, data)
    local ritual = type(data) == "table" and rituals[data.ritual]
    if not character or not ritual then
        return
    end
    if data.ok then
        say(character, true, (getText and getText("UI_SF_Ritual_Done", text(ritual.name))) or text(ritual.name))
        if ritual.show then
            call(ritual.show, character, { x = data.mx or data.x, y = data.my or data.y, z = data.z, data = data })
        end
    else
        local reason = text(data.reason or "UI_SF_Ritual_NotNow")
        if data.missing then
            reason = (getText and getText("UI_SF_Ritual_Missing", data.missing)) or reason
        end
        say(character, false, reason)
    end
    if character.isLocalPlayer and character:isLocalPlayer() then
        for _, fn in ipairs(resultListeners) do
            call(fn, character, data)
        end
    end
end

-- fn(character, data) on the performer's client once the world answers (the ritual window listens).
function SF.onRitualResult(fn)
    if type(fn) == "function" then
        resultListeners[#resultListeners + 1] = fn
    end
end

-- The client's request, once the ritual's timed action is done. Checks here first, so a refusal needs no trip.
function SF.performRitual(character, ritualId, object)
    local ok, reason, short = SF.canPerformRitual(character, ritualId, object)
    if not ok then
        R.show(character, { ritual = ritualId, ok = false, reason = reason,
            missing = short and R.offeringLabel(short) or nil })
        return false, reason
    end
    local square = object:getSquare()
    return SF.runEffect(character, R.EFFECT, nil, { ritual = ritualId, x = square:getX(), y = square:getY(),
        z = square:getZ() })
end

SF.registerEffect(R.EFFECT, {
    range = R.RANGE,
    waitForServer = true,
    server = function(caster, _, _, data)
        return R.serverPerform(caster, data)
    end,
    show = function(caster, _, _, data)
        R.show(caster, data)
    end,
})

if Events then
    if Events.EveryOneMinute then
        Events.EveryOneMinute.Add(R.everyOneMinute)
    end
    if Events.OnTick then
        Events.OnTick.Add(function() R.tickZones(false) end)
    end
    if Events.OnReceiveGlobalModData then
        Events.OnReceiveGlobalModData.Add(function(key, data)
            if key == R.ZONES_KEY and type(data) == "table" and ModData and ModData.add then
                ModData.add(key, data)
            end
        end)
    end
end

return SF
