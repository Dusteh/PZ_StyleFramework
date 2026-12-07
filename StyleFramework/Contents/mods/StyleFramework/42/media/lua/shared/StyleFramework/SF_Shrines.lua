-- Unified Shrine / Altar System:
-- Lets Style Framework mods register 1x2 world shrines with:
--   - Interactive actions (drag-and-drop item rituals with timed cast, character-picker summons, instant actions)
--   - Passive room auras (low light, ambient hum, zombie repulsion radius, sleep/rest wound healing & infection cure)
--   - Automatic pickup hooks (e.g. unbinding Traveler's Gate anchors when a shrine is picked up and moved)
--   - Unified right-click + Interact-key (E) UI via SF_ShrineUI.lua
--
-- Prepared for multiplayer (summon requests & server relay) but untested in live MP.
local SF = require "StyleFramework/SF_FastTravel"
require "StyleFramework/SF_Npcs"
local Summon = require "StyleFramework/SF_Summon"

local SH = {}
SF._Shrines = SH

local shrines = {}      -- id -> def
local shrineOrder = {}  -- { id, ... }
local activeLights = {} -- "x,y,z" -> IsoLightSource
local activeSounds = {} -- "x,y,z" -> { emitter = emitter, id = soundId }
local lastAuraMs = 0
local AURA_INTERVAL_MS = 1000

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.clock() or 0) * 1000)
end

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

function SF.registerShrine(id, def)
    if type(id) ~= "string" or id == "" or type(def) ~= "table" then
        error("StyleFramework.registerShrine: expected (id, table)", 2)
    end
    local isNew = shrines[id] == nil
    local spriteSet = {}
    if type(def.sprites) == "table" then
        for _, s in ipairs(def.sprites) do
            spriteSet[s] = true
        end
    end
    local actionsById = {}
    local actions = {}
    for _, act in ipairs(def.actions or {}) do
        if type(act) == "table" and type(act.id) == "string" then
            actions[#actions + 1] = act
            actionsById[act.id] = act
        end
    end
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

-- Passive Aura Tick (Light, Zombie Repulsion, Sleep/Rest Healing & Non-Zombie Infection Cure) --------------------

local function ensureLight(x, y, z, lightCfg)
    if not lightCfg then return end
    local key = x .. "," .. y .. "," .. z
    if activeLights[key] then return end
    local cell = getCell and getCell()
    if not (cell and cell.addLamppost and IsoLightSource and IsoLightSource.new) then return end
    local ok, ls = pcall(function()
        return IsoLightSource.new(x, y, z, lightCfg.r or 0.5, lightCfg.g or 0.75, lightCfg.b or 0.9,
            lightCfg.radius or 5)
    end)
    if ok and ls then
        cell:addLamppost(ls)
        activeLights[key] = ls
    end
end

local function repelZombiesAround(sx, sy, sz, radius)
    if not radius or radius <= 0 then return 0 end
    local cell = getCell and getCell()
    local zlist = cell and cell.getZombieList and cell:getZombieList()
    if not zlist then return 0 end
    local r2 = radius * radius
    local pushed = 0
    for i = 0, zlist:size() - 1 do
        local z = zlist:get(i)
        if z and (not z.isDead or not z:isDead()) and math.floor(z:getZ()) == sz then
            -- Never repel human NPCs disguised as zombies (Bandits/A-Life)
            if not (SF.isNpc and SF.isNpc(z)) then
                local dx = z:getX() - (sx + 0.5)
                local dy = z:getY() - (sy + 0.5)
                local d2 = dx * dx + dy * dy
                if d2 < r2 then
                    local len = math.sqrt(d2)
                    if len < 0.05 then dx, dy, len = 1, 0, 1 end
                    local ux, uy = dx / len, dy / len
                    local targetX = (sx + 0.5) + ux * (radius + 1.5)
                    local targetY = (sy + 0.5) + uy * (radius + 1.5)
                    if z.pathToLocationF then
                        z:pathToLocationF(targetX, targetY, sz)
                    elseif z.setX then
                        z:setX(z:getX() + ux * 0.6)
                        z:setY(z:getY() + uy * 0.6)
                    end
                    pushed = pushed + 1
                end
            end
        end
    end
    return pushed
end

local function applySleepHealing(player, aura)
    if not player or not player.getBodyDamage then return end
    local asleep = (player.isAsleep and player:isAsleep()) or (player.isSitOnGround and player:isSitOnGround())
    if not asleep then return end
    local bd = player:getBodyDamage()
    if not bd or not bd.getBodyParts then return end
    local healRate = resolveNum(aura.sleepHealBonus, 1.5)
    local clearInf = resolveBool(aura.clearNonZombieInfection, false)
    local parts = bd:getBodyParts()
    for i = 0, parts:size() - 1 do
        local bp = parts:get(i)
        if bp then
            if clearInf and bp.isInfectedWound and bp:isInfectedWound() then
                if bp.setInfectedWound then bp:setInfectedWound(false) end
                if bp.setWoundInfectionLevel then bp:setWoundInfectionLevel(0) end
            end
            if healRate > 0 then
                if bp.AddHealth then bp:AddHealth(healRate * 0.25) end
                if bp.getScratchTime and bp:getScratchTime() > 0 then
                    bp:setScratchTime(math.max(0, bp:getScratchTime() - healRate * 0.2))
                end
                if bp.getCutTime and bp:getCutTime() > 0 then
                    bp:setCutTime(math.max(0, bp:getCutTime() - healRate * 0.2))
                end
                if bp.getDeepWoundTime and bp:getDeepWoundTime() > 0 then
                    bp:setDeepWoundTime(math.max(0, bp:getDeepWoundTime() - healRate * 0.15))
                end
            end
        end
    end
end

function SH.tickAura(now)
    if #shrineOrder == 0 then return end
    now = now or nowMs()
    if now - lastAuraMs < AURA_INTERVAL_MS then return end
    lastAuraMs = now

    local player = (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer())
    if not player or (player.isDead and player:isDead()) then return end
    local cell = getCell and getCell()
    if not cell or not cell.getGridSquare then return end

    local px, py, pz = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
    local scanR = 14
    local handled = {}
    for dx = -scanR, scanR do
        for dy = -scanR, scanR do
            local sq = cell:getGridSquare(px + dx, py + dy, pz)
            if sq and sq.getObjects then
                local objs = sq:getObjects()
                for i = 0, objs:size() - 1 do
                    local obj = objs:get(i)
                    local def = SF.getShrineForObject(obj)
                    if def and def.aura then
                        local sx, sy, sz = sq:getX(), sq:getY(), sq:getZ()
                        local key = def.id .. ":" .. sx .. "," .. sy .. "," .. sz
                        if not handled[key] then
                            handled[key] = true
                            if def.aura.light then
                                ensureLight(sx, sy, sz, def.aura.light)
                            end
                            if def.aura.sound then
                                local soundR = resolveNum(def.aura.soundRadius, 10)
                                local skey = sx .. "," .. sy .. "," .. sz
                                if (dx * dx + dy * dy) <= (soundR * soundR) then
                                    ensureSound(sx, sy, sz, def.aura.sound, def.aura.soundVolume or 0.25)
                                else
                                    stopSoundAt(skey)
                                end
                            end
                            local repelR = resolveNum(def.aura.repelZombiesRadius, 0)
                            if repelR > 0 then
                                repelZombiesAround(sx, sy, sz, repelR)
                            end
                            local sleepR = resolveNum(def.aura.sleepRadius, 6)
                            if (dx * dx + dy * dy) <= (sleepR * sleepR) then
                                applySleepHealing(player, def.aura)
                            end
                        end
                    end
                end
            end
        end
    end
end

if Events and Events.OnTick then
    Events.OnTick.Add(function() SH.tickAura() end)
end

-- Consume-on-Read Registry (destroys single-use Holos / Tomes after finishing ISReadABook) -----------------------

local consumeRules = {} -- { { match = fn_or_prefix, message = str, onConsumed = fn }, ... }

function SF.registerConsumeOnRead(matchFnOrPrefix, message, onConsumed)
    if type(matchFnOrPrefix) ~= "function" and type(matchFnOrPrefix) ~= "string" then
        error("StyleFramework.registerConsumeOnRead: expected function or fullType prefix string", 2)
    end
    consumeRules[#consumeRules + 1] = { match = matchFnOrPrefix, message = message, onConsumed = onConsumed }
    return true
end

function SH.checkConsumeOnRead(character, item)
    if not character or not item then return false end
    local ft = item.getFullType and item:getFullType() or ""
    for _, rule in ipairs(consumeRules) do
        local matched
        if type(rule.match) == "string" then
            matched = ft:sub(1, #rule.match) == rule.match
        else
            local ok, res = pcall(rule.match, item, character)
            matched = ok and res == true
        end
        if matched then
            local cont = (item.getContainer and item:getContainer())
                or (character.getInventory and character:getInventory())
            if cont and cont.Remove then
                cont:Remove(item)
                if sendRemoveItemFromContainer then
                    pcall(sendRemoveItemFromContainer, cont, item)
                end
            end
            if rule.message and character.Say then
                character:Say(rule.message)
            end
            if type(rule.onConsumed) == "function" then
                local ok, err = pcall(rule.onConsumed, character, item)
                if not ok then log("consume_on_read_callback_failed", { item = ft, error = tostring(err) }) end
            end
            log("item_consumed_on_read", { item = ft })
            return true
        end
    end
    return false
end

local function installReadHook()
    if not ISReadABook or ISReadABook._sfConsumeHooked then return end
    local orig = ISReadABook.complete
    if type(orig) ~= "function" then return end
    ISReadABook._sfConsumeHooked = true
    ISReadABook.complete = function(self, ...)
        local res = orig(self, ...)
        if self and self.character and self.item then
            SH.checkConsumeOnRead(self.character, self.item)
        end
        return res
    end
end

if Events and Events.OnGameStart then
    Events.OnGameStart.Add(installReadHook)
end
installReadHook()

-- Helper for tests
function SH.reset()
    shrines = {}
    shrineOrder = {}
    activeLights = {}
    consumeRules = {}
    lastAuraMs = 0
end

SH.repelZombiesAround = repelZombiesAround
SH.applySleepHealing = applySleepHealing

return SF
