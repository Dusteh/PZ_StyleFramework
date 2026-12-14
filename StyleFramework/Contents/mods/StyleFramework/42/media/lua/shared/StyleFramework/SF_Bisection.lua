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

-- Register dedicated BodyLocations so waist/head and individual arm/leg masks stack cleanly without
-- colliding with vanilla clothing. Requires matching entries in media/registries.lua; guard against nil.
local BISECT_LOCATIONS = {
    "StyleFramework:BisectMask",
    "StyleFramework:BisectArmL",
    "StyleFramework:BisectArmR",
    "StyleFramework:BisectLegL",
    "StyleFramework:BisectLegR",
}
if BodyLocations and BodyLocations.getGroup and ItemBodyLocation and ResourceLocation then
    pcall(function()
        local group = BodyLocations.getGroup("Human")
        if group and group.getOrCreateLocation then
            for i = 1, #BISECT_LOCATIONS do
                local loc = ItemBodyLocation.get(ResourceLocation.of(BISECT_LOCATIONS[i]))
                if loc ~= nil then
                    group:getOrCreateLocation(loc)
                end
            end
        end
    end)
end

local Bisection = {}
SF._Bisection = Bisection

Bisection.STUMP_BLOODY = "StyleFramework.SF_Bisected_Waist"
Bisection.STUMP_CAUTERIZED = "StyleFramework.SF_Bisected_Waist_Cauterized"
Bisection.STUMP_LOWER_BLOODY = "StyleFramework.SF_Bisected_Lower"
Bisection.STUMP_LOWER_CAUTERIZED = "StyleFramework.SF_Bisected_Lower_Cauterized"
Bisection.STUMP_NECK_BLOODY = "StyleFramework.SF_Decapitated_Neck"
Bisection.STUMP_NECK_CAUTERIZED = "StyleFramework.SF_Decapitated_Neck_Cauterized"
Bisection.STUMP_HEAD_BLOODY = "StyleFramework.SF_Severed_Head"
Bisection.STUMP_HEAD_CAUTERIZED = "StyleFramework.SF_Severed_Head_Cauterized"
Bisection.STUMP_ARM_L_BLOODY = "StyleFramework.SF_Severed_Arm_L"
Bisection.STUMP_ARM_L_CAUTERIZED = "StyleFramework.SF_Severed_Arm_L_Cauterized"
Bisection.STUMP_ARM_R_BLOODY = "StyleFramework.SF_Severed_Arm_R"
Bisection.STUMP_ARM_R_CAUTERIZED = "StyleFramework.SF_Severed_Arm_R_Cauterized"
Bisection.STUMP_LEG_L_BLOODY = "StyleFramework.SF_Severed_Leg_L"
Bisection.STUMP_LEG_L_CAUTERIZED = "StyleFramework.SF_Severed_Leg_L_Cauterized"
Bisection.STUMP_LEG_R_BLOODY = "StyleFramework.SF_Severed_Leg_R"
Bisection.STUMP_LEG_R_CAUTERIZED = "StyleFramework.SF_Severed_Leg_R_Cauterized"

local HEAD_LOCATIONS = {
    hat = true,
    full_hat = true,
    fullhat = true,
    eyes = true,
    left_eye = true,
    right_eye = true,
    mask = true,
    mask_eyes = true,
    maskeyes = true,
    mask_full = true,
    maskfull = true,
    ears = true,
    ear_top = true,
    eartop = true,
    nose = true,
    make_up_eyes = true,
    make_up_eyes_shadow = true,
    make_up_full_face = true,
    make_up_lips = true,
}

local LOWER_LOCATIONS = {
    pants = true,
    pants_skinny = true,
    pants_extra = true,
    pantsextra = true,
    short_pants = true,
    shortpants = true,
    shorts_short = true,
    shortsshort = true,
    skirt = true,
    long_skirt = true,
    longskirt = true,
    dress = true,
    long_dress = true,
    longdress = true,
    shoes = true,
    socks = true,
    underwear_bottom = true,
    underwearbottom = true,
    underwear_extra1 = true,
    underwear_extra2 = true,
    belt = true,
    belt_extra = true,
    beltextra = true,
    fanny_pack_front = true,
    fannypackfront = true,
    fanny_pack_back = true,
    fannypackback = true,
    holster = true,
    holsterright = true,
    holsterleft = true,
    ankle_holster = true,
    ankleholster = true,
    legs1 = true,
    legs5 = true,
    thigh_left = true,
    thigh_right = true,
    knee_left = true,
    knee_right = true,
    kneepads = true,
    calf_left = true,
    calf_right = true,
    calf_left_texture = true,
    calf_right_texture = true,
    shin_left = true,
    shin_right = true,
    gaiter_left = true,
    gaiter_right = true,
    codpiece = true,
    tail = true,
}

local registry = {}
local order = {}
local reported = {}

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
        crawlChance = tonumber(spec.crawlChance) or 0.65,
        cauterize = spec.cauterize == true,
        minDamage = tonumber(spec.minDamage) or 0.3,
        sound = spec.sound,
        glowColor = spec.glowColor,
        moveCuts = type(spec.moveCuts) == "table" and spec.moveCuts or nil,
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

local function isHeadLocation(loc)
    if not loc then return false end
    local s = tostring(loc):lower()
    if HEAD_LOCATIONS[s] then return true end
    local short = s:match(":(.+)$")
    return short ~= nil and HEAD_LOCATIONS[short] == true
end

local LOWER_HOLE_PARTS = {
    "Groin",
    "UpperLeg_L",
    "UpperLeg_R",
    "LowerLeg_L",
    "LowerLeg_R",
    "Foot_L",
    "Foot_R",
}

local function trimUpperGarmentTail(iv)
    if not iv or not iv.setHole or not BloodBodyPartType then return end
    for i = 1, #LOWER_HOLE_PARTS do
        local part = BloodBodyPartType[LOWER_HOLE_PARTS[i]]
        if part ~= nil then
            pcall(iv.setHole, iv, part)
        end
    end
end

local function resolveVisualLocation(iv)
    if not iv then return nil end
    if iv.getScriptItem then
        local si = iv:getScriptItem()
        if si and si.getBodyLocation then return si:getBodyLocation() end
    end
    if ScriptManager and ScriptManager.instance and iv.getItemType then
        local si = ScriptManager.instance:FindItem(iv:getItemType())
        if si and si.getBodyLocation then return si:getBodyLocation() end
    end
    return nil
end

local function stripLowerVisualList(visuals)
    if not visuals or not visuals.size then return end
    for i = visuals:size() - 1, 0, -1 do
        local iv = visuals:get(i)
        if iv then
            local loc = resolveVisualLocation(iv)
            if isLowerLocation(loc) then
                -- Pass the ItemVisual object (not numeric index): Kahlua boxes Lua numbers as Double and
                -- routes remove(Double) to ArrayList.remove(Object), which silently fails on indices.
                visuals:remove(iv)
            else
                -- Trim lower tails of long coats, jackets, and boilersuits below the waist cut.
                trimUpperGarmentTail(iv)
            end
        end
    end
end

local function stripLowerBodyVisuals(visuals)
    if not visuals or not visuals.size then return end
    for i = visuals:size() - 1, 0, -1 do
        local iv = visuals:get(i)
        if iv then
            local loc = resolveVisualLocation(iv)
            local itemType = iv.getItemType and tostring(iv:getItemType()):lower() or ""
            if isLowerLocation(loc)
                or itemType:find("leg", 1, true)
                or itemType:find("foot", 1, true)
                or itemType:find("groin", 1, true)
                or itemType:find("knee", 1, true)
                or itemType:find("calf", 1, true)
                or itemType:find("shin", 1, true)
                or itemType:find("thigh", 1, true) then
                visuals:remove(iv)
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
            pcall(stripLowerBodyVisuals, hv:getBodyVisuals())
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
    -- Remove stripped lower-body items from inventory too so dying doesn't leave duplicate loot on the upper half.
    local inv = zombie.getInventory and zombie:getInventory() or nil
    for i = 1, #toRemove do
        if zombie.removeWornItem then
            pcall(zombie.removeWornItem, zombie, toRemove[i])
        end
        if inv and inv.Remove then
            pcall(inv.Remove, inv, toRemove[i])
        end
    end
end

local function ensureStumpWorn(zombie, stumpType)
    if type(instanceItem) ~= "function" or not zombie.setWornItem then return false end
    if zombie.getWornItems then
        local ok, worn = pcall(zombie.getWornItems, zombie)
        if ok and worn and worn.size then
            for i = 0, worn:size() - 1 do
                local wi = worn:get(i)
                local it = wi and wi.getItem and wi:getItem() or nil
                if it and it.getFullType and it:getFullType() == stumpType then
                    return true
                end
            end
        end
    end
    local ok, item = pcall(instanceItem, stumpType)
    if ok and item then
        local loc = item.getBodyLocation and item:getBodyLocation() or nil
        if loc then
            pcall(zombie.setWornItem, zombie, loc, item)
            if zombie.onWornItemsChanged then
                pcall(zombie.onWornItemsChanged, zombie)
            end
            return true
        end
    end
    return false
end

local function equipMaskVisual(zombie, itemType)
    local added = false
    if ItemVisual and ItemVisual.new and zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals then
            local okIv, iv = pcall(function()
                local v = ItemVisual:new()
                v:setItemType(itemType)
                return v
            end)
            if okIv and iv then
                visuals:add(iv)
                added = true
            end
        end
    end
    if ensureStumpWorn(zombie, itemType) then
        added = true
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

local function equipStump(zombie, cauterize)
    local stumpType = cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY
    return equipMaskVisual(zombie, stumpType)
end

local function snapshotLowerClothing(zombie)
    local out = {}
    local seen = {}
    if zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals and visuals.size then
            for i = 0, visuals:size() - 1 do
                local iv = visuals:get(i)
                local loc = resolveVisualLocation(iv)
                local itemType = iv and iv.getItemType and iv:getItemType() or nil
                if itemType and isLowerLocation(loc) then
                    local key = tostring(loc):lower()
                    seen[key] = true
                    out[#out + 1] = { itemType = itemType, loc = loc, visual = iv }
                end
            end
        end
    end
    if zombie.getWornItems then
        local ok, worn = pcall(zombie.getWornItems, zombie)
        if ok and worn and worn.size then
            for i = 0, worn:size() - 1 do
                local wi = worn:get(i)
                local loc = wi and wi.getLocation and wi:getLocation() or nil
                if isLowerLocation(loc) then
                    local key = tostring(loc):lower()
                    if not seen[key] then
                        local it = wi.getItem and wi:getItem() or nil
                        local itemType = it and it.getFullType and it:getFullType() or nil
                        if itemType then
                            seen[key] = true
                            local vis = it.getVisual and it:getVisual() or nil
                            out[#out + 1] = { itemType = itemType, loc = loc, visual = vis }
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Spawns a dead lower-half IsoDeadBody wearing the zombie's exact pre-bisection lower-body clothing,
-- skin tone, and gender, with SF_Bisected_Lower* hiding the upper body and capping the waist cut.
local function spawnLowerCorpse(zombie, cauterize, lowerClothing)
    if not IsoZombie or not IsoZombie.new or not IsoDeadBody or not IsoDeadBody.new then return nil end
    if type(getCell) ~= "function" then return nil end
    local cell = getCell()
    local sq = zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if not cell or not sq then return nil end

    local okDummy, dummy = pcall(IsoZombie.new, cell)
    if not okDummy or not dummy then return nil end

    if dummy.setCurrent then pcall(dummy.setCurrent, dummy, sq) end
    if dummy.setCurrentSquare then pcall(dummy.setCurrentSquare, dummy, sq) end
    if dummy.setX and zombie.getX then pcall(dummy.setX, dummy, zombie:getX()) end
    if dummy.setY and zombie.getY then pcall(dummy.setY, dummy, zombie:getY()) end
    if dummy.setZ and zombie.getZ then pcall(dummy.setZ, dummy, zombie:getZ()) end

    local isFemale = zombie.isFemale and zombie:isFemale() == true or false
    if dummy.setFemale then pcall(dummy.setFemale, dummy, isFemale) end
    if dummy.setFallOnFront then pcall(dummy.setFallOnFront, dummy, false) end
    if dummy.setFakeDead then pcall(dummy.setFakeDead, dummy, false) end
    if zombie.getForwardDirection and dummy.setForwardDirection then
        local okDir, dir = pcall(zombie.getForwardDirection, zombie)
        if okDir and dir and dir.getX and dir.getY then
            pcall(dummy.setForwardDirection, dummy, dir:getX(), dir:getY())
        end
    end

    -- Copy skin tone, rot stage, and blood/dirt, then clear hair/beard/upper overlays so nothing floats.
    if zombie.getHumanVisual and dummy.getHumanVisual then
        local okSrc, srcHv = pcall(zombie.getHumanVisual, zombie)
        local okDst, dstHv = pcall(dummy.getHumanVisual, dummy)
        if okSrc and srcHv and okDst and dstHv then
            if dstHv.copyFrom then pcall(dstHv.copyFrom, dstHv, srcHv) end
            if dstHv.setHairModel then pcall(dstHv.setHairModel, dstHv, "") end
            if dstHv.setBeardModel then pcall(dstHv.setBeardModel, dstHv, "") end
            if dstHv.getBodyVisuals then
                local okBv, bv = pcall(dstHv.getBodyVisuals, dstHv)
                if okBv and bv and bv.clear then pcall(bv.clear, bv) end
            end
        end
    end

    -- IsoDeadBody renders clothing from WornItems; equip cloned lower-body clothing + upper-body mask
    -- without adding anything to the container (zero loot duplication).
    if type(instanceItem) == "function" and dummy.setWornItem then
        for i = 1, #(lowerClothing or {}) do
            local entry = lowerClothing[i]
            local okIt, item = pcall(instanceItem, entry.itemType)
            if okIt and item then
                if entry.visual and item.getVisual then
                    local okVis, vis = pcall(item.getVisual, item)
                    if okVis and vis and vis.copyFrom then
                        pcall(vis.copyFrom, vis, entry.visual)
                    end
                end
                local loc = entry.loc or (item.getBodyLocation and item:getBodyLocation()) or nil
                if loc then
                    pcall(dummy.setWornItem, dummy, loc, item)
                end
            end
        end
        local lowerStumpType = cauterize and Bisection.STUMP_LOWER_CAUTERIZED or Bisection.STUMP_LOWER_BLOODY
        local okStump, stumpItem = pcall(instanceItem, lowerStumpType)
        if okStump and stumpItem then
            local stumpLoc = stumpItem.getBodyLocation and stumpItem:getBodyLocation() or nil
            if stumpLoc then
                pcall(dummy.setWornItem, dummy, stumpLoc, stumpItem)
            end
        end
    end

    if dummy.getModData then
        local okMd, dmd = pcall(dummy.getModData, dummy)
        if okMd and dmd then
            dmd.SFBisectedLower = true
            dmd.SFBisectedCauterized = cauterize
        end
    end

    -- bWasAlreadyDead = true skips OnDeadBodySpawn / kill-count side effects and removes dummy cleanly.
    local okBody, body = pcall(IsoDeadBody.new, dummy, true)
    if not okBody or not body then return nil end

    -- Never let severed legs wake up as a fake-dead or reanimating zombie.
    if body.setFakeDead then pcall(body.setFakeDead, body, false) end
    if body.setReanimateTime then pcall(body.setReanimateTime, body, -1.0) end

    -- Register with the square so B42 adds the corpse to the world and invalidates the render chunk.
    if sq.addCorpse then
        pcall(sq.addCorpse, sq, body, false)
    elseif body.addToWorld then
        pcall(body.addToWorld, body)
    end

    -- Clear container and mark explored so PZ never rolls random zombie loot on the severed legs.
    if body.getContainer then
        local okC, cont = pcall(body.getContainer, body)
        if okC and cont then
            if cont.clear then pcall(cont.clear, cont) end
            if cont.setExplored then pcall(cont.setExplored, cont, true) end
        end
    end
    return body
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

function Bisection.npcEnabled()
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and vars.BisectionOnNpcs ~= nil then
        return vars.BisectionOnNpcs == true
    end
    return true
end

function Bisection.livingHeadChance()
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and vars.LivingHeadChance ~= nil then
        local v = tonumber(vars.LivingHeadChance)
        if v then return math.max(0.0, math.min(1.0, v / 100.0)) end
    end
    return 0.25
end

-- Bisects a zombie (or lethal-hit NPC) at the waist. Returns { ok, crawled, cauterized, legs }.
function SF.bisect(zombie, opts)
    opts = opts or {}
    if not zombie or SF.isBisected(zombie) then
        return { ok = false, reason = "already_or_nil" }
    end
    local isNpc = SF.isNpc and SF.isNpc(zombie) == true or false
    if isNpc and (not Bisection.npcEnabled() or opts.allowNpc == false) then
        return { ok = false, reason = "is_npc" }
    end
    local md = zombie.getModData and zombie:getModData() or nil
    if not md then
        return { ok = false, reason = "no_moddata" }
    end
    if md.SFLivingHead == true then
        return { ok = false, reason = "is_living_head" }
    end

    local cauterize = opts.cauterize == true
    local crawl = opts.crawl
    if isNpc then
        -- Human NPCs (A-Life, Bandits, Echoes, Knoxbound) never survive bisection as zombie crawlers.
        crawl = false
    elseif crawl == nil then
        crawl = rand01() < Bisection.crawlChance(opts.crawlChance)
    end

    md.SFBisected = true
    md.SFBisectedCauterized = cauterize
    -- Waist bisection supersedes individual leg stumps.
    md.SFLegL = nil
    md.SFLegR = nil
    md.ZD_LegL = nil
    md.ZD_LegR = nil

    local lowerClothing = opts.spawnLegs ~= false and snapshotLowerClothing(zombie) or nil
    stripLowerClothing(zombie)
    equipStump(zombie, cauterize)

    local legs = nil
    if opts.spawnLegs ~= false then
        legs = spawnLowerCorpse(zombie, cauterize, lowerClothing)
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

function Bisection.chanceMultiplier()
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and vars.BisectionChanceMultiplier ~= nil then
        local v = tonumber(vars.BisectionChanceMultiplier)
        if v then return math.max(0.0, v) end
    end
    return 1.0
end

function Bisection.crawlChance(fallback)
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and vars.BisectionCrawlChance ~= nil then
        local v = tonumber(vars.BisectionCrawlChance)
        if v then return math.max(0.0, math.min(1.0, v / 100.0)) end
    end
    return tonumber(fallback) or 0.65
end

function Bisection.resolveMoveCut(attacker, entry)
    if not entry or not entry.moveCuts or not attacker or not attacker.getVariableString then
        return { cut = "waist", chanceMult = 1.0 }
    end
    local ok, move = pcall(attacker.getVariableString, attacker, "SFMove")
    if not ok or type(move) ~= "string" or move == "" then
        return { cut = "waist", chanceMult = 1.0 }
    end
    local spec = entry.moveCuts[move]
    if not spec then
        local short = move:match(":(.+)$")
        if short then spec = entry.moveCuts[short] end
    end
    if type(spec) ~= "table" then
        return { cut = "waist", chanceMult = 1.0 }
    end
    return {
        cut = spec.cut or "waist",
        chanceMult = tonumber(spec.chanceMult) or 1.0,
    }
end

function Bisection.hasZD()
    return type(ZombieDismemberment) == "table"
        and type(ZombieDismemberment.VISUALS) == "table"
        and type(ZombieDismemberment.getData) == "function"
        and type(ZombieDismemberment.trueZombieID) == "function"
end

local ARM_SIDE_LOCATIONS = {
    L = {
        left_wrist = true, leftwrist = true,
        left_middle_finger = true, left_ring_finger = true,
        fore_arm_left = true, elbow_left = true, left_arm = true, hands_left = true,
    },
    R = {
        right_wrist = true, rightwrist = true,
        right_middle_finger = true, right_ring_finger = true,
        fore_arm_right = true, elbow_right = true, right_arm = true, hands_right = true,
    },
}

local LEG_SIDE_LOCATIONS = {
    L = {
        thigh_left = true, knee_left = true, calf_left = true, calf_left_texture = true,
        shin_left = true, gaiter_left = true,
    },
    R = {
        thigh_right = true, knee_right = true, calf_right = true, calf_right_texture = true,
        shin_right = true, gaiter_right = true,
    },
}

local LIMB_HOLE_PARTS = {
    arm_L = { "UpperArm_L", "ForeArm_L", "Hand_L" },
    arm_R = { "UpperArm_R", "ForeArm_R", "Hand_R" },
    leg_L = { "UpperLeg_L", "LowerLeg_L", "Foot_L" },
    leg_R = { "UpperLeg_R", "LowerLeg_R", "Foot_R" },
}

local function matchesLocationSet(loc, set)
    if not loc or not set then return false end
    local s = tostring(loc):lower()
    if set[s] then return true end
    local short = s:match(":(.+)$")
    return short ~= nil and set[short] == true
end

local function trimLimbClothing(zombie, cut, side)
    local sideSet = (cut == "arm") and ARM_SIDE_LOCATIONS[side] or LEG_SIDE_LOCATIONS[side]
    local holes = LIMB_HOLE_PARTS[cut .. "_" .. side]
    if zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals and visuals.size then
            for i = visuals:size() - 1, 0, -1 do
                local iv = visuals:get(i)
                if iv then
                    if matchesLocationSet(resolveVisualLocation(iv), sideSet) then
                        visuals:remove(iv)
                    elseif holes and iv.setHole and BloodBodyPartType then
                        for h = 1, #holes do
                            local part = BloodBodyPartType[holes[h]]
                            if part ~= nil then pcall(iv.setHole, iv, part) end
                        end
                    end
                end
            end
        end
    end
    if zombie.getWornItems then
        local ok, worn = pcall(zombie.getWornItems, zombie)
        if ok and worn and worn.size then
            local inv = zombie.getInventory and zombie:getInventory() or nil
            local toRemove = {}
            for i = 0, worn:size() - 1 do
                local wi = worn:get(i)
                local loc = wi and wi.getLocation and wi:getLocation() or nil
                if matchesLocationSet(loc, sideSet) then
                    local it = wi.getItem and wi:getItem() or nil
                    if it then toRemove[#toRemove + 1] = it end
                end
            end
            for i = 1, #toRemove do
                if zombie.removeWornItem then pcall(zombie.removeWornItem, zombie, toRemove[i]) end
                if inv and inv.Remove then pcall(inv.Remove, inv, toRemove[i]) end
            end
        end
    end
end

local function limbStumpItem(cut, side, cauterize)
    if cut == "arm" then
        if side == "L" then
            return cauterize and Bisection.STUMP_ARM_L_CAUTERIZED or Bisection.STUMP_ARM_L_BLOODY
        end
        return cauterize and Bisection.STUMP_ARM_R_CAUTERIZED or Bisection.STUMP_ARM_R_BLOODY
    elseif cut == "leg" then
        if side == "L" then
            return cauterize and Bisection.STUMP_LEG_L_CAUTERIZED or Bisection.STUMP_LEG_L_BLOODY
        end
        return cauterize and Bisection.STUMP_LEG_R_CAUTERIZED or Bisection.STUMP_LEG_R_BLOODY
    end
    return nil
end

-- Standalone limb sever (arm, leg, or head): works 100% natively in Style Framework with zero ZD dependency.
-- Returns { ok, cut, side, cauterized }.
function SF.severLimb(zombie, cut, opts)
    opts = opts or {}
    if not zombie then return { ok = false, reason = "nil" } end
    if cut == "head" then
        return SF.decapitate(zombie, opts)
    end
    if SF.isNpc and SF.isNpc(zombie) then
        return { ok = false, reason = "is_npc" }
    end
    local md = zombie.getModData and zombie:getModData() or nil
    if not md then return { ok = false, reason = "no_moddata" } end
    if md.SFLivingHead == true or md.SFDecapitated == true then
        return { ok = false, reason = "already_or_head" }
    end

    local cauterize = opts.cauterize == true
    local side = nil
    if cut == "arm" then
        if not md.SFArmL and (md.SFArmR or rand01() < 0.5) then
            side = "L"
            md.SFArmL = true
        elseif not md.SFArmR then
            side = "R"
            md.SFArmR = true
        else
            return { ok = false, reason = "already_severed" }
        end
    elseif cut == "leg" then
        if SF.isBisected(zombie) then return { ok = false, reason = "already_bisected" } end
        if not md.SFLegL and (md.SFLegR or rand01() < 0.5) then
            side = "L"
            md.SFLegL = true
        elseif not md.SFLegR then
            side = "R"
            md.SFLegR = true
        else
            return { ok = false, reason = "already_severed" }
        end
    else
        return { ok = false, reason = "unknown_cut" }
    end

    md.SFBisectedCauterized = cauterize
    trimLimbClothing(zombie, cut, side)
    local stumpType = limbStumpItem(cut, side, cauterize)
    if stumpType then
        equipMaskVisual(zombie, stumpType)
    end

    if cauterize then
        flashCauterizeLight(zombie, opts.glowColor)
    end
    if opts.sound and zombie.playSound then
        pcall(zombie.playSound, zombie, opts.sound)
    end

    if opts.survive and zombie.setHealth then
        local hp = zombie.getHealth and zombie:getHealth() or 0.0
        local keepHp = math.max(0.22, math.min(0.45, hp > 0.22 and hp or 0.30))
        pcall(zombie.setHealth, zombie, keepHp)
    end
    if cut == "leg" then
        if zombie.setCanWalk then pcall(zombie.setCanWalk, zombie, false) end
        if zombie.setBecomeCrawler then pcall(zombie.setBecomeCrawler, zombie, true) end
        if zombie.isCrawling and not zombie:isCrawling() and zombie.toggleCrawling then
            pcall(zombie.toggleCrawling, zombie)
        end
    end

    if SF.trace then
        print(string.format("[StyleFramework] event=sever_limb cut=%s side=%s cauterize=%s survive=%s",
            tostring(cut), tostring(side), tostring(cauterize), tostring(opts.survive == true)))
    end
    return { ok = true, cut = cut, side = side, cauterized = cauterize }
end

local function snapshotHeadClothing(zombie)
    local out = {}
    local seen = {}
    if zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals and visuals.size then
            for i = 0, visuals:size() - 1 do
                local iv = visuals:get(i)
                local loc = resolveVisualLocation(iv)
                local itemType = iv and iv.getItemType and iv:getItemType() or nil
                if itemType and isHeadLocation(loc) then
                    local key = tostring(loc):lower()
                    seen[key] = true
                    out[#out + 1] = { itemType = itemType, loc = loc, visual = iv }
                end
            end
        end
    end
    return out
end

local function stripHeadClothing(zombie)
    if zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals and visuals.size then
            for i = visuals:size() - 1, 0, -1 do
                local iv = visuals:get(i)
                if iv and isHeadLocation(resolveVisualLocation(iv)) then
                    visuals:remove(iv)
                end
            end
        end
    end
    if zombie.getHumanVisual then
        local ok, hv = pcall(zombie.getHumanVisual, zombie)
        if ok and hv then
            if hv.setHairModel then pcall(hv.setHairModel, hv, "") end
            if hv.setBeardModel then pcall(hv.setBeardModel, hv, "") end
        end
    end
    if zombie.getWornItems then
        local ok, worn = pcall(zombie.getWornItems, zombie)
        if ok and worn and worn.size then
            local inv = zombie.getInventory and zombie:getInventory() or nil
            local toRemove = {}
            for i = 0, worn:size() - 1 do
                local wi = worn:get(i)
                local loc = wi and wi.getLocation and wi:getLocation() or nil
                if isHeadLocation(loc) then
                    local it = wi.getItem and wi:getItem() or nil
                    if it then toRemove[#toRemove + 1] = it end
                end
            end
            for i = 1, #toRemove do
                if zombie.removeWornItem then pcall(zombie.removeWornItem, zombie, toRemove[i]) end
                if inv and inv.Remove then pcall(inv.Remove, inv, toRemove[i]) end
            end
        end
    end
end

local function isHeadBodyVisual(itemType)
    local s = tostring(itemType or ""):lower()
    return s:find("head", 1, true) ~= nil
        or s:find("face", 1, true) ~= nil
        or s:find("skull", 1, true) ~= nil
        or s:find("eye", 1, true) ~= nil
        or s:find("mouth", 1, true) ~= nil
        or s:find("neck", 1, true) ~= nil
end

local function stripNonHeadClothing(zombie, headMask)
    local removedAny = false
    if zombie.getItemVisuals then
        local ok, visuals = pcall(zombie.getItemVisuals, zombie)
        if ok and visuals and visuals.size then
            for i = visuals:size() - 1, 0, -1 do
                local iv = visuals:get(i)
                local ft = iv and iv.getItemType and iv:getItemType() or nil
                if iv and ft ~= headMask and not isHeadLocation(resolveVisualLocation(iv)) then
                    visuals:remove(iv)
                    removedAny = true
                end
            end
        end
    end
    if zombie.getHumanVisual then
        local ok, hv = pcall(zombie.getHumanVisual, zombie)
        if ok and hv and hv.getBodyVisuals then
            local okBv, bv = pcall(hv.getBodyVisuals, hv)
            if okBv and bv and bv.size then
                for i = bv:size() - 1, 0, -1 do
                    local iv = bv:get(i)
                    local ft = iv and iv.getItemType and iv:getItemType() or nil
                    if iv and not isHeadLocation(resolveVisualLocation(iv)) and not isHeadBodyVisual(ft) then
                        bv:remove(iv)
                        removedAny = true
                    end
                end
            end
        end
    end
    if zombie.getWornItems then
        local ok, worn = pcall(zombie.getWornItems, zombie)
        if ok and worn and worn.size then
            local inv = zombie.getInventory and zombie:getInventory() or nil
            local toRemove = {}
            for i = 0, worn:size() - 1 do
                local wi = worn:get(i)
                local loc = wi and wi.getLocation and wi:getLocation() or nil
                local it = wi and wi.getItem and wi:getItem() or nil
                local ft = it and it.getFullType and it:getFullType() or nil
                if it and ft ~= headMask and not isHeadLocation(loc) then
                    toRemove[#toRemove + 1] = it
                end
            end
            for i = 1, #toRemove do
                if zombie.removeWornItem then pcall(zombie.removeWornItem, zombie, toRemove[i]) end
                if inv and inv.Remove then pcall(inv.Remove, inv, toRemove[i]) end
                removedAny = true
            end
        end
    end
    return removedAny
end

local function applyLivingHeadVisuals(headZed, srcHv, headClothing, cauterize)
    if srcHv and headZed.getHumanVisual then
        local okDst, dstHv = pcall(headZed.getHumanVisual, headZed)
        if okDst and dstHv and dstHv.copyFrom then
            pcall(dstHv.copyFrom, dstHv, srcHv)
        end
    end
    local headMask = cauterize and Bisection.STUMP_HEAD_CAUTERIZED or Bisection.STUMP_HEAD_BLOODY
    if headZed.getItemVisuals then
        local okV, visuals = pcall(headZed.getItemVisuals, headZed)
        if okV and visuals and visuals.clear then
            pcall(visuals.clear, visuals)
        end
        if okV and visuals and ItemVisual and ItemVisual.new then
            for i = 1, #(headClothing or {}) do
                local entry = headClothing[i]
                pcall(function()
                    local iv = ItemVisual:new()
                    iv:setItemType(entry.itemType)
                    if entry.visual and iv.copyFrom then iv:copyFrom(entry.visual) end
                    visuals:add(iv)
                end)
            end
        end
    end
    if headZed.clearWornItems then pcall(headZed.clearWornItems, headZed) end
    stripNonHeadClothing(headZed, headMask)
    equipMaskVisual(headZed, headMask)
end

-- Spawns a pinned, low-HP living zombie head on the ground wearing SF_Severed_Head* (all body parts masked
-- except Head) plus the zombie's hair/beard/hat/glasses. Stays grounded and snaps at ankles until stomped/slashed.
local function spawnLivingHead(zombie, cauterize, headClothing)
    local sq = zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if not sq then return nil end
    local tx = sq.getX and sq:getX() or math.floor(zombie:getX() or 0)
    local ty = sq.getY and sq:getY() or math.floor(zombie:getY() or 0)
    local tz = sq.getZ and sq:getZ() or math.floor(zombie:getZ() or 0)
    local isFemale = zombie.isFemale and zombie:isFemale() == true or false

    local headZed = nil
    if type(addZombiesInOutfit) == "function" then
        local okL, list = pcall(addZombiesInOutfit, tx, ty, tz, 1, nil, isFemale and 100 or 0)
        if okL and list and list.size and list:size() > 0 then
            headZed = list:get(0)
        end
    end
    if not headZed then return nil end

    local hx = (zombie.getX and zombie:getX() or tx) + 0.18
    local hy = (zombie.getY and zombie:getY() or ty) + 0.18
    local hz = zombie.getZ and zombie:getZ() or tz
    if headZed.setX then pcall(headZed.setX, headZed, hx) end
    if headZed.setY then pcall(headZed.setY, headZed, hy) end
    if headZed.setZ then pcall(headZed.setZ, headZed, hz) end
    if headZed.setFemale then pcall(headZed.setFemale, headZed, isFemale) end

    local srcHv = zombie.getHumanVisual and zombie:getHumanVisual() or nil
    applyLivingHeadVisuals(headZed, srcHv, headClothing, cauterize)

    if headZed.setHealth then pcall(headZed.setHealth, headZed, 0.15) end
    if headZed.setCanWalk then pcall(headZed.setCanWalk, headZed, false) end
    if headZed.setBecomeCrawler then pcall(headZed.setBecomeCrawler, headZed, true) end
    if headZed.isCrawling and not headZed:isCrawling() and headZed.toggleCrawling then
        pcall(headZed.toggleCrawling, headZed)
    end
    if headZed.knockDown then pcall(headZed.knockDown, headZed, false) end
    if headZed.setUseless then pcall(headZed.setUseless, headZed, true) end

    local hmd = headZed.getModData and headZed:getModData() or nil
    if hmd then
        hmd.SFLivingHead = true
        hmd.SFBisectedCauterized = cauterize
        hmd.SFHeadX = hx
        hmd.SFHeadY = hy
        hmd.SFHeadLastSnap = 0
    end
    return headZed
end

-- Decapitates a zombie (or lethal-hit NPC) cleanly using SF_Decapitated_Neck* (works standalone and with ZD),
-- and optionally spawns a living snapping head on the ground. Returns { ok, cauterized, livingHead, head }.
function SF.decapitate(zombie, opts)
    opts = opts or {}
    if not zombie then return { ok = false, reason = "nil" } end
    local md = zombie.getModData and zombie:getModData() or nil
    if not md or md.SFDecapitated == true or md.SFLivingHead == true then
        return { ok = false, reason = "already_or_head" }
    end
    local isNpc = SF.isNpc and SF.isNpc(zombie) == true or false
    if isNpc and (not Bisection.npcEnabled() or opts.allowNpc == false) then
        return { ok = false, reason = "is_npc" }
    end

    local cauterize = opts.cauterize == true
    local livingHead = opts.livingHead
    if isNpc then
        livingHead = false
    elseif livingHead == nil then
        livingHead = rand01() < Bisection.livingHeadChance()
    end

    local headClothing = livingHead and snapshotHeadClothing(zombie) or nil
    md.SFDecapitated = true
    md.SFBisectedCauterized = cauterize
    stripHeadClothing(zombie)
    local neckMask = cauterize and Bisection.STUMP_NECK_CAUTERIZED or Bisection.STUMP_NECK_BLOODY
    equipMaskVisual(zombie, neckMask)

    if cauterize then
        flashCauterizeLight(zombie, opts.glowColor)
    end
    if opts.sound and zombie.playSound then
        pcall(zombie.playSound, zombie, opts.sound)
    end

    local head = nil
    if livingHead then
        head = spawnLivingHead(zombie, cauterize, headClothing)
    end

    if zombie.Kill then
        pcall(zombie.Kill, zombie, opts.attacker)
    elseif zombie.setHealth then
        pcall(zombie.setHealth, zombie, 0.0)
    end

    if SF.trace then
        print(string.format("[StyleFramework] event=decapitate cauterize=%s livingHead=%s",
            tostring(cauterize), tostring(head ~= nil)))
    end
    return { ok = true, cauterized = cauterize, livingHead = head ~= nil, head = head }
end

local function onWeaponHitCharacter(attacker, target, weapon, damage)
    if not attacker or not target or not weapon then return end
    if type(instanceof) == "function" and not instanceof(target, "IsoZombie") then return end
    local tmd = target.getModData and target:getModData() or nil
    if tmd and (tmd.SFLivingHead == true or tmd.SFDecapitated == true) then return end
    if SF.isBisected(target) then return end
    if target.isCrawling and target:isCrawling() then return end

    local isNpc = SF.isNpc and SF.isNpc(target) == true or false
    if isNpc and not Bisection.npcEnabled() then return end

    local sandboxMult = Bisection.chanceMultiplier()
    if sandboxMult <= 0.0 then return end

    local dmg = tonumber(damage) or 0.0
    local entry = SF.bisectionFor(attacker, target, weapon, dmg)
    if not entry or dmg < entry.minDamage then return end

    local hp = target.getHealth and target:getHealth() or 1.0
    -- NPCs (A-Life, Bandits, Echoes, Knoxbound) only trigger on lethal blows so living AI is never disrupted.
    if isNpc and dmg < hp then return end

    local mc = Bisection.resolveMoveCut(attacker, entry)
    if mc.cut == "none" or mc.chanceMult <= 0.0 then return end

    local chance = entry.chance * mc.chanceMult * sandboxMult
    local heavy = attacker.getVariableBoolean and attacker:getVariableBoolean("SFHeavy") == true
    if dmg >= hp or heavy then
        chance = chance * 1.5
    end
    chance = math.min(0.95, chance)
    if rand01() >= chance then return end

    if mc.cut == "head" then
        SF.decapitate(target, {
            cauterize = entry.cauterize,
            sound = entry.sound,
            glowColor = entry.glowColor,
            attacker = attacker,
        })
        return
    end

    if (mc.cut == "arm" or mc.cut == "leg") and not isNpc then
        local survive = rand01() < Bisection.crawlChance(entry.crawlChance)
        if survive and target.setAvoidDamage and dmg >= hp then
            pcall(target.setAvoidDamage, target, true)
        end
        local sev = SF.severLimb(target, mc.cut, {
            cauterize = entry.cauterize,
            sound = entry.sound,
            glowColor = entry.glowColor,
            attacker = attacker,
            heavy = heavy,
            survive = survive,
        })
        if sev.ok then return end
    end

    local crawl = (not isNpc) and (rand01() < Bisection.crawlChance(entry.crawlChance))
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

local function ensureZdHeadGuard()
    if type(ZombieDismemberment) == "table"
        and type(ZombieDismemberment.isNPC) == "function"
        and not ZombieDismemberment._sfHeadGuard then
        local origIsNpc = ZombieDismemberment.isNPC
        ZombieDismemberment._sfHeadGuard = true
        ZombieDismemberment.isNPC = function(character, md)
            local m = md or (character and character.getModData and character:getModData()) or nil
            if m and (m.SFLivingHead == true or m.SFBisectedLower == true) then
                return true
            end
            return origIsNpc(character, md)
        end
    end
end

local function updateLivingHead(zombie, md)
    ensureZdHeadGuard()
    if md.SFHeadX and zombie.setX then pcall(zombie.setX, zombie, md.SFHeadX) end
    if md.SFHeadY and zombie.setY then pcall(zombie.setY, zombie, md.SFHeadY) end
    local cauterize = md.SFBisectedCauterized == true
    local headMask = cauterize and Bisection.STUMP_HEAD_CAUTERIZED or Bisection.STUMP_HEAD_BLOODY
    local stripped = stripNonHeadClothing(zombie, headMask)
    if not hasStumpVisual(zombie, headMask) then
        equipMaskVisual(zombie, headMask)
    elseif stripped and zombie.resetModelNextFrame then
        pcall(zombie.resetModelNextFrame, zombie)
    end
    -- Face nearest player within 3 tiles and snap/groan if they step right on top of the head.
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p and p.getX and p.getY and not (p.isDead and p:isDead()) then
            local dx = p:getX() - (md.SFHeadX or zombie:getX() or 0)
            local dy = p:getY() - (md.SFHeadY or zombie:getY() or 0)
            local d2 = dx * dx + dy * dy
            if d2 > 0.0001 and d2 <= 9.0 and zombie.setForwardDirection then
                local len = math.sqrt(d2)
                pcall(zombie.setForwardDirection, zombie, dx / len, dy / len)
            end
            if d2 <= 0.30 then
                local nowMs = type(getTimestampMs) == "function" and getTimestampMs() or 0
                if nowMs == 0 or nowMs - (md.SFHeadLastSnap or 0) >= 2200 then
                    md.SFHeadLastSnap = nowMs
                    if zombie.playSound then pcall(zombie.playSound, zombie, "ZombieBite") end
                end
            end
        end
    end
end

local function ensureLimbStumps(zombie, md, onDeath)
    local cauterize = md.SFBisectedCauterized == true
    local limbs = {
        { flag = md.SFArmL, cut = "arm", side = "L" },
        { flag = md.SFArmR, cut = "arm", side = "R" },
        { flag = md.SFLegL, cut = "leg", side = "L" },
        { flag = md.SFLegR, cut = "leg", side = "R" },
    }
    for i = 1, #limbs do
        local l = limbs[i]
        if l.flag == true then
            local st = limbStumpItem(l.cut, l.side, cauterize)
            if st then
                if not hasStumpVisual(zombie, st) then
                    trimLimbClothing(zombie, l.cut, l.side)
                    equipMaskVisual(zombie, st)
                elseif onDeath then
                    ensureStumpWorn(zombie, st)
                end
            end
        end
    end
end

local function onZombieUpdate(zombie)
    if not zombie or not zombie.getModData then return end
    local md = zombie:getModData()
    if not md then return end
    if md.SFLivingHead == true then
        updateLivingHead(zombie, md)
        return
    end
    if md.SFBisected == true then
        ensureBisectedVisual(zombie)
    end
    if md.SFArmL or md.SFArmR or md.SFLegL or md.SFLegR then
        ensureLimbStumps(zombie, md, false)
    end
end

local function onZombieDead(zombie)
    if not zombie or not zombie.getModData then return end
    local md = zombie:getModData()
    if not md then return end
    local cauterize = md.SFBisectedCauterized == true
    if md.SFLivingHead == true then
        local headMask = cauterize and Bisection.STUMP_HEAD_CAUTERIZED or Bisection.STUMP_HEAD_BLOODY
        stripNonHeadClothing(zombie, headMask)
        if not hasStumpVisual(zombie, headMask) then
            equipMaskVisual(zombie, headMask)
        else
            ensureStumpWorn(zombie, headMask)
        end
        return
    end
    if md.SFArmL or md.SFArmR or md.SFLegL or md.SFLegR then
        ensureLimbStumps(zombie, md, true)
    end
    if md.SFDecapitated == true then
        local neckMask = cauterize and Bisection.STUMP_NECK_CAUTERIZED or Bisection.STUMP_NECK_BLOODY
        stripHeadClothing(zombie)
        if not hasStumpVisual(zombie, neckMask) then
            equipMaskVisual(zombie, neckMask)
        else
            ensureStumpWorn(zombie, neckMask)
        end
        return
    end
    if md.SFBisected ~= true then return end
    local stumpType = cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY
    if zombie.isCrawling and zombie:isCrawling() and zombie.setFallOnFront then
        -- Keep crawling upper half face-down so it doesn't flip onto its back before IsoDeadBody snaps it back.
        pcall(zombie.setFallOnFront, zombie, true)
    end
    stripLowerClothing(zombie)
    if not hasStumpVisual(zombie, stumpType) then
        equipStump(zombie, cauterize)
    else
        -- DoZombieInventory() rebuilds WornItems before OnZombieDead; make sure the stump is worn on the corpse.
        ensureStumpWorn(zombie, stumpType)
    end
    if SF.trace then
        local wCount = zombie.getWornItems and zombie:getWornItems() and zombie:getWornItems():size() or -1
        local vCount = zombie.getItemVisuals and zombie:getItemVisuals() and zombie:getItemVisuals():size() or -1
        print(string.format("[StyleFramework] event=bisect_dead cauterize=%s worn=%d visuals=%d",
            tostring(cauterize), wCount, vCount))
    end
end

local function ensureCorpseStump(corpse, stumpType, stripPred)
    if not corpse or not corpse.getWornItems then return false end
    local okW, worn = pcall(corpse.getWornItems, corpse)
    if not okW or not worn or not worn.size then return false end

    stripPred = stripPred or isLowerLocation
    local inv = corpse.getContainer and corpse:getContainer() or nil
    local hasStump = false
    for i = worn:size() - 1, 0, -1 do
        local wi = worn:get(i)
        local loc = wi and wi.getLocation and wi:getLocation() or nil
        local it = wi and wi.getItem and wi:getItem() or nil
        local ft = it and it.getFullType and it:getFullType() or nil
        if ft == stumpType then
            hasStump = true
        elseif stripPred(loc) and it then
            if worn.remove then pcall(worn.remove, worn, it) end
            if inv and inv.Remove then pcall(inv.Remove, inv, it) end
        end
    end

    if not hasStump then
        local item = nil
        if inv and inv.AddItem then
            local okAdd, added = pcall(inv.AddItem, inv, stumpType)
            if okAdd then item = added end
        elseif type(instanceItem) == "function" then
            local okInst, inst = pcall(instanceItem, stumpType)
            if okInst then item = inst end
        end
        if item then
            local loc = item.getBodyLocation and item:getBodyLocation() or nil
            if loc and worn.setItem then
                pcall(worn.setItem, worn, loc, item)
                hasStump = true
            end
        end
    end

    if corpse.invalidateCorpse then pcall(corpse.invalidateCorpse, corpse) end
    if corpse.invalidateRenderChunkLevel then pcall(corpse.invalidateRenderChunkLevel, corpse, 2) end
    if corpse.setInvalidateNextRender then pcall(corpse.setInvalidateNextRender, corpse, true) end
    return hasStump
end

local function isNonHeadLocation(loc)
    return not isHeadLocation(loc)
end

local function onDeadBodySpawn(corpse)
    if not corpse or not corpse.getModData then return end
    local md = corpse:getModData()
    if not md or md.SFBisectedLower == true then return end
    local cauterize = md.SFBisectedCauterized == true
    if md.SFLivingHead == true then
        local headMask = cauterize and Bisection.STUMP_HEAD_CAUTERIZED or Bisection.STUMP_HEAD_BLOODY
        if corpse.getContainer then
            local okC, cont = pcall(corpse.getContainer, corpse)
            if okC and cont then
                if cont.clear then pcall(cont.clear, cont) end
                if cont.setExplored then pcall(cont.setExplored, cont, true) end
            end
        end
        ensureCorpseStump(corpse, headMask, isNonHeadLocation)
        return
    end
    if md.SFDecapitated == true then
        local neckMask = cauterize and Bisection.STUMP_NECK_CAUTERIZED or Bisection.STUMP_NECK_BLOODY
        if corpse.getHumanVisual then
            local okH, hv = pcall(corpse.getHumanVisual, corpse)
            if okH and hv then
                if hv.setHairModel then pcall(hv.setHairModel, hv, "") end
                if hv.setBeardModel then pcall(hv.setBeardModel, hv, "") end
            end
        end
        ensureCorpseStump(corpse, neckMask, isHeadLocation)
        return
    end
    if md.SFBisected == true then
        local stumpType = cauterize and Bisection.STUMP_CAUTERIZED or Bisection.STUMP_BLOODY
        ensureCorpseStump(corpse, stumpType, isLowerLocation)
    end
    if md.SFArmL == true then
        ensureCorpseStump(corpse, limbStumpItem("arm", "L", cauterize), function() return false end)
    end
    if md.SFArmR == true then
        ensureCorpseStump(corpse, limbStumpItem("arm", "R", cauterize), function() return false end)
    end
    if md.SFLegL == true then
        ensureCorpseStump(corpse, limbStumpItem("leg", "L", cauterize), function() return false end)
    end
    if md.SFLegR == true then
        ensureCorpseStump(corpse, limbStumpItem("leg", "R", cauterize), function() return false end)
    end
end

ensureZdHeadGuard()

Bisection._onWeaponHitCharacter = onWeaponHitCharacter
Bisection._onZombieUpdate = onZombieUpdate
Bisection._onZombieDead = onZombieDead
Bisection._onDeadBodySpawn = onDeadBodySpawn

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
    if Events.OnDeadBodySpawn then
        Events.OnDeadBodySpawn.Add(onDeadBodySpawn)
    end
end

return SF
