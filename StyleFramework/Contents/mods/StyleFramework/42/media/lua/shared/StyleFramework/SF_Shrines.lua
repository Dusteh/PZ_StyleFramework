-- Unified Shrine / Altar System:
-- Lets Style Framework mods register 1x2 world shrines with:
--   - Interactive actions (drag-and-drop item rituals with timed cast, character-picker summons, instant actions)
--   - Passive room auras (low light, ambient hum, zombie repulsion radius, sleep/rest wound healing & infection cure)
--   - Automatic pickup hooks (e.g. unbinding Traveler's Gate anchors when a shrine is picked up and moved)
--   - Effects while somebody uses it, on every client (SF.registerShrineRitual, SF_ShrineRitual.lua)
--   - Unified right-click + Interact-key (E) UI via SF_ShrineUI.lua
--
-- Prepared for multiplayer (summon requests & server relay) but untested in live MP.
local SF = require "StyleFramework/SF_FastTravel"
require "StyleFramework/SF_Npcs"
local Summon = require "StyleFramework/SF_Summon"
local ShrineAura = require "StyleFramework/SF_ShrineAura"
require "StyleFramework/SF_ShrineRitual"

local SH = {}
SF._Shrines = SH

local shrines = {}      -- id -> def
local shrineOrder = {}  -- { id, ... }
local activeLights = {} -- "x,y,z" -> IsoLightSource
local activeSounds = {} -- "x,y,z" -> { emitter = emitter, id = soundId }

local function log(event, fields)
    if SF._Abilities and SF._Abilities.log then
        SF._Abilities.log(event, fields)
    elseif SF.log then
        SF.log(event, fields)
    else
        local parts = { "[StyleFramework]", tostring(event) }
        for k, v in pairs(fields or {}) do
            parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
        end
        print(table.concat(parts, " "))
    end
end

local function resolveNum(v, default)
    if type(v) == "function" then
        local ok, r = pcall(v)
        return (ok and tonumber(r)) or default
    end
    return tonumber(v) or default
end

local function resolveBool(v, default)
    if v == nil then return default end
    if type(v) == "function" then
        local ok, r = pcall(v)
        return ok and (r == true) or default
    end
    return v == true
end

local function spriteNameOf(obj)
    if not obj then return nil end
    local spr = obj.getSprite and obj:getSprite()
    if spr and spr.getName then return spr:getName() end
    if obj.getTextureName then return obj:getTextureName() end
    return nil
end

-- Registration ---------------------------------------------------------------------------------------------------

local function spriteSetOf(sprites)
    local spriteSet = {}
    if type(sprites) == "table" then
        for _, s in ipairs(sprites) do
            spriteSet[s] = true
        end
    end
    return spriteSet
end

-- The actions with a string id, in order, and the same by id (a later one with the same id wins there).
local function actionsOf(list)
    local actionsById = {}
    local actions = {}
    for _, act in ipairs(list or {}) do
        if type(act) == "table" and type(act.id) == "string" then
            actions[#actions + 1] = act
            actionsById[act.id] = act
        end
    end
    return actions, actionsById
end

function SF.registerShrine(id, def)
    if type(id) ~= "string" or id == "" or type(def) ~= "table" then
        error("StyleFramework.registerShrine: expected (id, table)", 2)
    end
    local isNew = shrines[id] == nil
    local spriteSet = spriteSetOf(def.sprites)
    local actions, actionsById = actionsOf(def.actions)
    shrines[id] = {
        id = id,
        name = def.name or id,
        description = def.description or "",
        colour = def.colour or { 0.7, 0.85, 1.0 },
        spritePrefix = type(def.spritePrefix) == "string" and def.spritePrefix or nil,
        spriteSet = spriteSet,
        actions = actions,
        actionsById = actionsById,
        aura = def.aura,
        onPickup = def.onPickup,
        onPlace = def.onPlace,
    }
    if isNew then
        shrineOrder[#shrineOrder + 1] = id
    end
    log("shrine_registered", { id = id, actions = #actions })
    return shrines[id]
end

function SF.getShrine(id)
    return shrines[id]
end

function SF.getShrines()
    local out = {}
    for i, id in ipairs(shrineOrder) do
        out[i] = shrines[id]
    end
    return out
end

function SF.getShrineForSprite(spriteName)
    if type(spriteName) ~= "string" or spriteName == "" then return nil end
    for _, id in ipairs(shrineOrder) do
        local def = shrines[id]
        if def.spriteSet[spriteName] then return def end
        if def.spritePrefix and spriteName:sub(1, #def.spritePrefix) == def.spritePrefix then
            return def
        end
    end
    return nil
end

function SF.getShrineForObject(obj)
    return SF.getShrineForSprite(spriteNameOf(obj))
end

function SF.findNearbyShrine(player, radius)
    if not player then return nil, nil end
    local cell = getCell and getCell()
    if not cell or not cell.getGridSquare then return nil, nil end
    local px, py, pz = player:getX(), player:getY(), math.floor(player:getZ())
    local r = math.ceil(radius or 2)
    local bestObj, bestDef, bestD2 = nil, nil, (radius or 2.2) ^ 2 + 0.01
    for dx = -r, r do
        for dy = -r, r do
            local sq = cell:getGridSquare(math.floor(px) + dx, math.floor(py) + dy, pz)
            if sq and sq.getObjects then
                local objs = sq:getObjects()
                for i = 0, objs:size() - 1 do
                    local obj = objs:get(i)
                    local def = SF.getShrineForObject(obj)
                    if def then
                        local ox = sq:getX() + 0.5
                        local oy = sq:getY() + 0.5
                        local d2 = (ox - px) ^ 2 + (oy - py) ^ 2
                        if d2 < bestD2 then
                            bestObj, bestDef, bestD2 = obj, def, d2
                        end
                    end
                end
            end
        end
    end
    return bestObj, bestDef
end

-- Action Execution -----------------------------------------------------------------------------------------------

function SF.executeShrineAction(player, shrineId, actionId, shrineObj, payload)
    local def = shrines[shrineId]
    if not def then return false, "Unknown shrine." end
    local act = def.actionsById[actionId]
    if not act then return false, "Unknown shrine action." end
    if type(act.available) == "function" then
        local okA, why = act.available(player, shrineObj)
        if not okA then return false, why or "Unavailable." end
    end
    if type(act.execute) ~= "function" then
        return false, "Action has no handler."
    end
    local ok, res, msg = pcall(act.execute, player, shrineObj, payload)
    if not ok then
        log("shrine_action_error", { shrine = shrineId, action = actionId, err = tostring(res) })
        return false, "Shrine ritual failed: " .. tostring(res)
    end
    log("shrine_action_executed", { shrine = shrineId, action = actionId, ok = tostring(res == true) })
    return res == true, msg or (res == true and "Done." or "Failed.")
end

-- Reusable Summon System (Named NPCs + Online MP Players) --------------------------------------------------------

-- SF.listSummonTargets and SF.summonCharacter: SF_Summon.lua.
Summon.setup(SF, { log = log, resolveNum = resolveNum, resolveBool = resolveBool })

-- Pickup Hook (Unbind Traveler's Gate & Clean Up Lights) ---------------------------------------------------------

local function stopSoundAt(key)
    local entry = activeSounds[key]
    if entry then
        if entry.emitter and entry.emitter.stopSound and entry.id then
            pcall(function() entry.emitter:stopSound(entry.id) end)
        end
        activeSounds[key] = nil
    end
end

local function ensureSound(x, y, z, soundName, volume)
    if type(soundName) ~= "string" or soundName == "" then return end
    local key = x .. "," .. y .. "," .. z
    local cur = activeSounds[key]
    if cur and cur.emitter and cur.emitter.isPlaying and cur.emitter:isPlaying(cur.id) then
        return
    end
    local world = getWorld and getWorld()
    local emitter = world and world.getFreeEmitter and world:getFreeEmitter(x + 0.5, y + 0.5, z)
    if emitter and emitter.playSound then
        local ok, sid = pcall(function() return emitter:playSound(soundName) end)
        if ok and sid then
            if emitter.setVolume then
                pcall(function() emitter:setVolume(sid, volume or 0.25) end)
            end
            activeSounds[key] = { emitter = emitter, id = sid }
        end
    end
end

local function removeLightAt(x, y, z)
    local key = math.floor(x) .. "," .. math.floor(y) .. "," .. math.floor(z)
    stopSoundAt(key)
    local light = activeLights[key]
    if light then
        local cell = getCell and getCell()
        if cell and cell.removeLamppost then
            pcall(function() cell:removeLamppost(light) end)
        end
        activeLights[key] = nil
    end
end

function SH.notifyPickup(player, x, y, z, spriteName)
    local def = SF.getShrineForSprite(spriteName)
    if not def then return false end
    removeLightAt(x, y, z)
    if type(def.onPickup) == "function" then
        local ok, err = pcall(def.onPickup, player, x, y, z, spriteName)
        if not ok then
            log("shrine_pickup_hook_error", { shrine = def.id, err = tostring(err) })
        end
    end
    log("shrine_picked_up", { shrine = def.id, x = math.floor(x), y = math.floor(y), z = math.floor(z) })
    return true
end

local function installMoveableHook()
    if not ISMoveableSpriteProps or ISMoveableSpriteProps._sfShrineHooked then return end
    local orig = ISMoveableSpriteProps.pickUpMoveableInternal
    if type(orig) ~= "function" then return end
    ISMoveableSpriteProps._sfShrineHooked = true
    ISMoveableSpriteProps.pickUpMoveableInternal = function(self, character, square, object, ...)
        local spr = spriteNameOf(object)
        local sx = square and square:getX()
        local sy = square and square:getY()
        local sz = square and square:getZ()
        local res = orig(self, character, square, object, ...)
        if spr and sx and sy and sz then
            SH.notifyPickup(character, sx, sy, sz, spr)
        end
        return res
    end
end

if Events and Events.OnGameStart then
    Events.OnGameStart.Add(installMoveableHook)
end
installMoveableHook()

-- Passive Aura Tick (Light, Zombie Repulsion, Sleep/Rest Healing & Non-Zombie Infection Cure) and --------------
-- Consume-on-Read Registry (single-use Holos / Tomes): SF_ShrineAura.lua. setup defines SH.tickAura,
-- SF.registerConsumeOnRead, SH.checkConsumeOnRead, SH.repelZombiesAround, SH.applySleepHealing and registers the
-- OnTick handler and the ISReadABook hook here, as these sections did.
local aura = ShrineAura.setup(SF, {
    SH = SH, log = log, resolveNum = resolveNum, resolveBool = resolveBool,
    shrineCount = function() return #shrineOrder end,
    lights = function() return activeLights end,
    ensureSound = ensureSound, stopSoundAt = stopSoundAt,
})

-- Helper for tests
function SH.reset()
    shrines = {}
    shrineOrder = {}
    activeLights = {}
    aura.reset()
end

return SF
