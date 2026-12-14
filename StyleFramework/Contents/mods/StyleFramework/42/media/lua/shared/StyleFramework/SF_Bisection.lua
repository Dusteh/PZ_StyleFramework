-- Bisection: open registry for weapons/styles that can bisect zombies at the waist, leaving the upper half to
-- crawl after the player while the severed lower half topples to the floor.
--
--   local SF = require "StyleFramework/SF_Bisection"
--
--   SF.registerBisection{
--       id = "mymod_bisect",
--       items = { "MyMod.Blade" },        -- explicit full types (or matches = function(attacker, target, weapon, dmg))
--       chance = 0.35,                    -- base chance (0-1) on a qualifying hit
--       crawlChance = 0.65,               -- chance (0-1) the upper torso survives and crawls to attack
--       cauterize = true,                 -- true: charred/glowing stump + ember flash; false: bloody stump
--       minDamage = 0.3,                  -- minimum hit damage to trigger (default 0.3)
--       sound = "MyMod_Sizzle",           -- optional sound played on the cut
--       glowColor = { 1.0, 0.45, 0.12 },  -- optional ember IsoLightSource RGB when cauterize = true
--   }
--   SF.unregisterBisection(id)
--   SF.bisectionFor(attacker, target, weapon, damage)
--   SF.bisect(zombie, opts)
--   SF.isBisected(zombie)
--
-- Prepared for multiplayer (server-validated via SF_Effects) but untested in real multiplayer.
local SF = require "StyleFramework/SF_Combat"
require "StyleFramework/SF_Effects"

-- Register a dedicated BodyLocation so the waist mask never collides with vanilla clothing or ZD slots.
-- Requires StyleFramework:BisectMask to be declared in media/registries.lua; guard against nil so a missing
-- registry entry can never insert a null BodyLocation into the Human group.
if BodyLocations and BodyLocations.getGroup and ItemBodyLocation and ResourceLocation then
    pcall(function()
        local loc = ItemBodyLocation.get(ResourceLocation.of("StyleFramework:BisectMask"))
        if loc ~= nil then
            local group = BodyLocations.getGroup("Human")
            if group and group.getOrCreateLocation then
                group:getOrCreateLocation(loc)
            end
        end
    end)
end

local Bisection = {}
SF._Bisection = Bisection

Bisection.STUMP_BLOODY = "StyleFramework.SF_Bisected_Waist"
Bisection.STUMP_CAUTERIZED = "StyleFramework.SF_Bisected_Waist_Cauterized"
Bisection.LEGS_BLOODY = "StyleFramework.SF_SeveredLegs"
Bisection.LEGS_CAUTERIZED = "StyleFramework.SF_SeveredLegs_Cauterized"
Bisection.TOPPLE_DELAY = 0.12
Bisection.TOPPLE_DURATION = 0.36
Bisection.TOPPLE_ANGLES = { 0.0, 30.0, 60.0, 90.0 }

local LOWER_LOCATIONS = {
    pants = true,
    skirt = true,
    dress = true,
    shoes = true,
    socks = true,
    underwearbottom = true,
    belt = true,
    beltextra = true,
    legs1 = true,
    legs5 = true,
    thigh_left = true,
    thigh_right = true,
    knee_left = true,
    knee_right = true,
    calf_left = true,
    calf_right = true,
    ankleholster = true,
    tail = true,
}

local registry = {}
local order = {}
local reported = {}
local toppling = {} -- { item, elapsed, delay, duration, dir }

local function checkId(fnName, id)
    if type(id) ~= "string" or not id:find("^[%w_%.:%-]+$") or #id > 64 then
        error("StyleFramework." .. fnName .. ": id must be letters, digits, _ . : - (at most 64)", 3)
    end
end

local function reportOnce(id, err)
    if reported[id] then return end
    reported[id] = true
    print("[StyleFramework] event=bisection_match_error id=" .. tostring(id) .. " error=" .. tostring(err))
end

local function rand01()
    if ZombRandFloat then
        return ZombRandFloat(0.0, 1.0)
    end
    return math.random()
end

function SF.registerBisection(spec)
    if type(spec) ~= "table" then
        error("StyleFramework.registerBisection: expected a table", 2)
    end
    checkId("registerBisection", spec.id)
    local itemSet = nil
    if type(spec.items) == "table" then
        itemSet = {}
        for i = 1, #spec.items do
            itemSet[spec.items[i]] = true
        end
    end
    if not itemSet and type(spec.matches) ~= "function" then
        error("StyleFramework.registerBisection(" .. spec.id .. "): needs items or matches", 2)
    end
    local entry = {
        id = spec.id,
        itemSet = itemSet,
        matches = spec.matches,
        chance = tonumber(spec.chance) or 0.25,
        crawlChance = tonumber(spec.crawlChance) or 0.6,
        cauterize = spec.cauterize == true,
        minDamage = tonumber(spec.minDamage) or 0.3,
        sound = spec.sound,
        glowColor = spec.glowColor,
    }
    if not registry[spec.id] then
        order[#order + 1] = spec.id
    end
    registry[spec.id] = entry
    return entry
end

function SF.unregisterBisection(id)
    if not registry[id] then return false end
    registry[id] = nil
    for i = 1, #order do
        if order[i] == id then
            table.remove(order, i)
            break
        end
    end
    return true
end

function SF.bisectionFor(attacker, target, weapon, damage)
    local fullType = weapon and weapon.getFullType and weapon:getFullType() or nil
    for i = 1, #order do
        local entry = registry[order[i]]
        if entry then
            local okItem = (not entry.itemSet) or (fullType ~= nil and entry.itemSet[fullType] == true)
            if okItem then
                if not entry.matches then
                    return entry
                end
                local ok, matched = pcall(entry.matches, attacker, target, weapon, damage)
                if not ok then
                    reportOnce(entry.id, matched)
                elseif matched then
                    return entry
                end
            end
        end
    end
    return nil
end

function SF.isBisected(zombie)
    if not zombie or not zombie.getModData then return false end
    local md = zombie:getModData()
    return md ~= nil and md.SFBisected == true
end

local function isLowerLocation(loc)
    if not loc then return false end
    local s = tostring(loc):lower()
    if LOWER_LOCATIONS[s] then return true end
    local short = s:match(":(.+)$")
    return short ~= nil and LOWER_LOCATIONS[short] == true
end

local function stripLowerVisualList(visuals)
    if not visuals or not visuals.size then return end
    for i = visuals:size() - 1, 0, -1 do
        local iv = visuals:get(i)
        if iv then
            local loc = nil
            if iv.getScriptItem then
                local si = iv:getScriptItem()
                if si and si.getBodyLocation then loc = si:getBodyLocation() end
            end
            if not loc and ScriptManager and ScriptManager.instance and iv.getItemType then
                local si = ScriptManager.instance:FindItem(iv:getItemType())
                if si and si.getBodyLocation then loc = si:getBodyLocation() end
            end
            if isLowerLocation(loc) then
                visuals:remove(i)
            end
        end
    end
end

local function stripLowerClothing(zombie)
    if zombie.getItemVisuals then
        pcall(stripLowerVisualList, zombie:getItemVisuals())
    end
    if zombie.getHumanVisual then
        local ok, hv = pcall(zombie.getHumanVisual, zombie)
        if ok and hv and hv.getBodyVisuals then
            pcall(stripLowerVisualList, hv:getBodyVisuals())
        end
    end
    if not zombie.getWornItems then return end
    local worn = zombie:getWornItems()
    if not worn or not worn.size then return end
    local toRemove = {}
    for i = 0, worn:size() - 1 do
        local wi = worn:get(i)
        local loc = wi and wi.getLocation and wi:getLocation() or nil
        if isLowerLocation(loc) then
            local it = wi.getItem and wi:getItem() or nil
            if it then toRemove[#toRemove + 1] = it end
        end
    end
    for i = 1, #toRemove do
        if zombie.removeWornItem then
            pcall(zombie.removeWornItem, zombie, toRemove[i])
        end
    end
end

local function equipStump(zombie, cauterize)
    local stumpType = cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY
    local added = false
    if ItemVisual and ItemVisual.new and zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals then
            local okIv, iv = pcall(function()
                local v = ItemVisual:new()
                v:setItemType(stumpType)
                return v
            end)
            if okIv and iv then
                visuals:add(iv)
                added = true
            end
        end
    end
    if type(instanceItem) == "function" then
        local ok, item = pcall(instanceItem, stumpType)
        if ok and item and zombie.setWornItem then
            local loc = item.getBodyLocation and item:getBodyLocation() or nil
            if loc then
                pcall(zombie.setWornItem, zombie, loc, item)
                added = true
            end
        end
    end
    if added then
        if zombie.resetModelNextFrame then
            pcall(zombie.resetModelNextFrame, zombie)
        elseif zombie.resetModel then
            pcall(zombie.resetModel, zombie)
        end
    end
    return added
end

local function sampleLowerTint(zombie)
    local r, g, b = 0.25, 0.30, 0.38 -- default dark denim fallback
    if not zombie or not zombie.getItemVisuals then return r, g, b end
    local ok, visuals = pcall(zombie.getItemVisuals, zombie)
    if not ok or not visuals or not visuals.size then return r, g, b end
    for i = 0, visuals:size() - 1 do
        local iv = visuals:get(i)
        if iv then
            local loc = nil
            if iv.getScriptItem then
                local si = iv:getScriptItem()
                if si and si.getBodyLocation then loc = si:getBodyLocation() end
            end
            local s = loc and tostring(loc):lower() or ""
            if s:find("pants", 1, true) or s:find("skirt", 1, true) or s:find("dress", 1, true) then
                local okTint, col = pcall(function()
                    local ci = iv.getClothingItem and iv:getClothingItem() or nil
                    return iv.getTint and iv:getTint(ci) or nil
                end)
                if okTint and col and col.getRedFloat then
                    return col:getRedFloat(), col:getGreenFloat(), col:getBlueFloat()
                end
            end
        end
    end
    return r, g, b
end

local function spawnTopplingLegs(zombie, cauterize, tint)
    local sq = zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if not sq or not sq.AddWorldInventoryItem then return nil end
    local legsType = cauterize and Bisection.LEGS_CAUTERIZED or Bisection.LEGS_BLOODY
    local ox = math.max(0.1, math.min(0.9, (zombie:getX() or 0) - sq:getX()))
    local oy = math.max(0.1, math.min(0.9, (zombie:getY() or 0) - sq:getY()))
    local ok, item = pcall(sq.AddWorldInventoryItem, sq, legsType, ox, oy, 0.0)
    if not ok or not item then return nil end
    if tint and Color and Color.new and item.setColor then
        pcall(function()
            item:setColor(Color.new(tint[1], tint[2], tint[3], 1.0))
            if item.setCustomColor then item:setCustomColor(true) end
        end)
    end
    local yaw = 0.0
    if zombie.getForwardDirection then
        local dir = zombie:getForwardDirection()
        if dir and dir.getX and dir.getY then
            local raw = math.deg(math.atan2(dir:getY(), dir:getX())) % 360.0
            yaw = (math.floor((raw + 7.5) / 15.0) * 15.0) % 360.0
        end
    end
    if item.setWorldXRotation then item:setWorldXRotation(0.0) end
    if item.setWorldYRotation then item:setWorldYRotation(0.0) end
    if item.setWorldZRotation then item:setWorldZRotation(yaw) end
    toppling[#toppling + 1] = {
        item = item,
        elapsed = 0.0,
        delay = Bisection.TOPPLE_DELAY,
        duration = Bisection.TOPPLE_DURATION,
        stepIdx = 1,
    }
    return item
end

local function flashCauterizeLight(zombie, glowColor)
    if not IsoLightSource or type(getCell) ~= "function" then return end
    local cell = getCell()
    local sq = zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if not cell or not sq then return end
    local c = glowColor or { 1.0, 0.48, 0.14 }
    pcall(function()
        local light = IsoLightSource.new(sq:getX(), sq:getY(), sq:getZ(), c[1], c[2], c[3], 3, 35)
        cell:addLamppost(light)
    end)
end

-- Bisects a zombie at the waist. Returns a result table { ok, crawled, cauterized, legs }.
function SF.bisect(zombie, opts)
    opts = opts or {}
    if not zombie or SF.isBisected(zombie) then
        return { ok = false, reason = "already_or_nil" }
    end
    if SF.isNpc and SF.isNpc(zombie) then
        return { ok = false, reason = "is_npc" }
    end
    local md = zombie.getModData and zombie:getModData() or nil
    if not md then
        return { ok = false, reason = "no_moddata" }
    end

    local cauterize = opts.cauterize == true
    local crawl = opts.crawl
    if crawl == nil then
        crawl = rand01() < (tonumber(opts.crawlChance) or 0.6)
    end

    md.SFBisected = true
    md.SFBisectedCauterized = cauterize

    local tr, tg, tb = sampleLowerTint(zombie)
    stripLowerClothing(zombie)
    equipStump(zombie, cauterize)

    local legs = nil
    if opts.spawnLegs ~= false then
        legs = spawnTopplingLegs(zombie, cauterize, { tr, tg, tb })
    end

    if cauterize then
        flashCauterizeLight(zombie, opts.glowColor)
    end
    if opts.sound and zombie.playSound then
        pcall(zombie.playSound, zombie, opts.sound)
    end

    if crawl then
        -- Keep the upper half alive at low health and force crawler AI/animations.
        if zombie.setHealth then
            local hp = zombie.getHealth and zombie:getHealth() or 0.0
            local crawlHp = math.max(0.22, math.min(0.45, hp > 0.22 and hp or 0.30))
            pcall(zombie.setHealth, zombie, crawlHp)
        end
        if zombie.setCanWalk then pcall(zombie.setCanWalk, zombie, false) end
        if zombie.setBecomeCrawler then pcall(zombie.setBecomeCrawler, zombie, true) end
        if zombie.isCrawling and not zombie:isCrawling() and zombie.toggleCrawling then
            pcall(zombie.toggleCrawling, zombie)
        end
        if zombie.knockDown then pcall(zombie.knockDown, zombie, false) end
    end

    if SF.trace then
        print(string.format("[StyleFramework] event=bisect cauterize=%s crawl=%s",
            tostring(cauterize), tostring(crawl)))
    end

    return { ok = true, crawled = crawl, cauterized = cauterize, legs = legs }
end

function Bisection.stepTopple(dt)
    if #toppling == 0 then return end
    dt = dt or 0.016
    local angles = Bisection.TOPPLE_ANGLES
    local n = #angles
    for i = #toppling, 1, -1 do
        local entry = toppling[i]
        entry.elapsed = entry.elapsed + dt
        if entry.elapsed >= entry.delay then
            local t = math.min(1.0, (entry.elapsed - entry.delay) / entry.duration)
            -- Quantized keyframes avoid WorldItemAtlas rebake strobing on every tick.
            local idx = math.min(n, 1 + math.floor(t * (n - 1) + 0.0001))
            if idx ~= entry.stepIdx then
                entry.stepIdx = idx
                if entry.item and entry.item.setWorldXRotation then
                    pcall(entry.item.setWorldXRotation, entry.item, angles[idx])
                end
            end
            if t >= 1.0 then
                table.remove(toppling, i)
            end
        end
    end
end

function Bisection.topplingCount()
    return #toppling
end

local function onWeaponHitCharacter(attacker, target, weapon, damage)
    if not attacker or not target or not weapon then return end
    if type(instanceof) == "function" and not instanceof(target, "IsoZombie") then return end
    if SF.isNpc and SF.isNpc(target) then return end
    if SF.isBisected(target) then return end
    if target.isCrawling and target:isCrawling() then return end

    local dmg = tonumber(damage) or 0.0
    local entry = SF.bisectionFor(attacker, target, weapon, dmg)
    if not entry or dmg < entry.minDamage then return end

    local chance = entry.chance
    local hp = target.getHealth and target:getHealth() or 1.0
    local heavy = attacker.getVariableBoolean and attacker:getVariableBoolean("SFHeavy") == true
    if dmg >= hp or heavy then
        chance = math.min(0.95, chance * 1.5)
    end
    if rand01() >= chance then return end

    local crawl = rand01() < entry.crawlChance
    if crawl and target.setAvoidDamage and dmg >= hp then
        -- Prevent the lethal blow from insta-killing before the crawling upper half takes over.
        pcall(target.setAvoidDamage, target, true)
    end
    SF.bisect(target, {
        cauterize = entry.cauterize,
        crawl = crawl,
        sound = entry.sound,
        glowColor = entry.glowColor,
    })
end

local function hasStumpVisual(zombie, stumpType)
    if not zombie.getItemVisuals then return false end
    local ok, visuals = pcall(zombie.getItemVisuals, zombie)
    if not ok or not visuals or not visuals.size then return false end
    for i = 0, visuals:size() - 1 do
        local iv = visuals:get(i)
        if iv and iv.getItemType and iv:getItemType() == stumpType then
            return true
        end
    end
    return false
end

local function ensureBisectedVisual(zombie)
    if not SF.isBisected(zombie) then return end
    local md = zombie:getModData()
    local cauterize = md and md.SFBisectedCauterized == true
    local stumpType = cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY
    if not hasStumpVisual(zombie, stumpType) then
        stripLowerClothing(zombie)
        equipStump(zombie, cauterize)
    end
end

local function onZombieUpdate(zombie)
    if not SF.isBisected(zombie) then return end
    ensureBisectedVisual(zombie)
end

local function onZombieDead(zombie)
    if not SF.isBisected(zombie) then return end
    local md = zombie:getModData()
    local cauterize = md and md.SFBisectedCauterized == true
    stripLowerClothing(zombie)
    if not hasStumpVisual(zombie, cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY) then
        equipStump(zombie, cauterize)
    end
end

Bisection._onWeaponHitCharacter = onWeaponHitCharacter
Bisection._onZombieUpdate = onZombieUpdate
Bisection._onZombieDead = onZombieDead

if type(Events) == "table" then
    if Events.OnWeaponHitCharacter then
        Events.OnWeaponHitCharacter.Add(onWeaponHitCharacter)
    end
    if Events.OnZombieUpdate then
        Events.OnZombieUpdate.Add(onZombieUpdate)
    end
    if Events.OnZombieDead then
        Events.OnZombieDead.Add(onZombieDead)
    end
    if Events.OnTick then
        Events.OnTick.Add(function()
            local dt = (getGameTime and getGameTime() and getGameTime():getRealworldSecondsSinceLastUpdate()) or 0.016
            Bisection.stepTopple(math.min(0.1, math.max(0.001, dt)))
        end)
    end
end

return SF
