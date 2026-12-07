-- Reusable Summon System (Named NPCs + Online MP Players), moved from SF_Shrines.lua, which requires this file and
-- calls Summon.setup(SF, deps) once; mods use SF.listSummonTargets and SF.summonCharacter as before. Loading this
-- file alone defines nothing: setup puts the functions on SF.
local Summon = {}

-- Set by Summon.setup: the framework and SF_Shrines.lua's helpers.
local SF, log, resolveNum, resolveBool

-- The functions setup puts on SF.
local api = {}

local function characterDisplayName(c)
    if not c then return nil end
    if c.getDescriptor then
        local d = c:getDescriptor()
        if d then
            local fn = d.getForename and d:getForename() or ""
            local sn = d.getSurname and d:getSurname() or ""
            local full = (fn .. " " .. sn):gsub("^%s+", ""):gsub("%s+$", "")
            if full ~= "" then return full end
        end
    end
    if c.getUsername then
        local u = c:getUsername()
        if u and u ~= "" then return u end
    end
    if c.getFullName then
        local n = c:getFullName()
        if n and n ~= "" then return n end
    end
    return nil
end

function api.listSummonTargets(requester)
    local out = {}
    local seen = {}
    -- 1) Online multiplayer players (excluding requester)
    if getOnlinePlayers then
        local okP, plist = pcall(getOnlinePlayers)
        if okP and plist and plist.size then
            for i = 0, plist:size() - 1 do
                local p = plist:get(i)
                if p and p ~= requester and (not p.isDead or not p:isDead()) then
                    local uname = (p.getUsername and p:getUsername()) or characterDisplayName(p) or ("Player_" .. i)
                    local key = "player:" .. uname
                    if not seen[key] then
                        seen[key] = true
                        out[#out + 1] = {
                            id = key,
                            kind = "player",
                            name = uname,
                            label = uname .. " [Player]",
                            ref = p,
                        }
                    end
                end
            end
        end
    end
    -- 2) Named NPCs across all loaded NPC mods (via SF.forEachNpc)
    pcall(function()
        SF.forEachNpc(function(npc)
            if not npc or (npc.isDead and npc:isDead()) then return end
            local name = characterDisplayName(npc)
            if not name or name == "" then return end
            local npcId = (SF.npcId and SF.npcId(npc)) or tostring(npc)
            local key = "npc:" .. tostring(npcId)
            if not seen[key] then
                seen[key] = true
                local kindId = (SF.npcKind and SF.npcKind(npc)) or "npc"
                out[#out + 1] = {
                    id = key,
                    kind = "npc",
                    name = name,
                    label = name .. " [NPC - " .. kindId .. "]",
                    ref = npc,
                }
            end
        end)
    end)
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind == "player" end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

local function teleportCharacterNear(target, x, y, z)
    local tx = math.floor(x) + 1.5
    local ty = math.floor(y) + 0.5
    local tz = math.floor(z)
    if target.teleportTo then
        target:teleportTo(tx, ty, tz)
    else
        if target.setX then target:setX(tx) end
        if target.setY then target:setY(ty) end
        if target.setZ then target:setZ(tz) end
        if target.setLx then target:setLx(tx) end
        if target.setLy then target:setLy(ty) end
        if target.setLz then target:setLz(tz) end
    end
end

-- A named NPC: rolls against opts.npcSuccessChance (default 60) and teleports it next to (rx, ry, rz).
local function summonNpc(target, opts, rx, ry, rz)
    local npc = target.ref
    if not npc or (npc.isDead and npc:isDead()) then
        return false, target.name .. " is no longer alive."
    end
    local chance = resolveNum(opts.npcSuccessChance, 60)
    local roll = (opts.rollFn and opts.rollFn()) or (ZombRand and ZombRand(100)) or math.random(0, 99)
    if roll >= chance then
        log("shrine_summon_failed", { target = target.name, kind = "npc", roll = roll, chance = chance })
        return false, "The summoning failed (" .. target.name .. " resisted the call)."
    end
    teleportCharacterNear(npc, rx, ry, rz)
    log("shrine_summon_succeeded", {
        target = target.name, kind = "npc", x = math.floor(rx), y = math.floor(ry), z = rz,
    })
    return true, target.name .. " has been summoned to the shrine!"
end

-- An MP client asks the server to summon the player (SF_RelayServer.lua's shrineSummonRequest).
local function relaySummon(requester, target, allowDecline, rx, ry, rz)
    sendClientCommand(requester, "StyleFramework", "shrineSummonRequest", {
        targetUsername = target.name,
        x = rx, y = ry, z = rz,
        allowDecline = allowDecline,
    })
    log("shrine_summon_sent", { target = target.name, kind = "player", allowDecline = tostring(allowDecline) })
    return true, allowDecline
        and ("Summon request sent to " .. target.name .. ".")
        or ("Summoning " .. target.name .. "...")
end

-- Single-player / listen-server direct fallback: asks the target (SF._ShrineUI.promptSummon) or teleports it.
local function summonPlayerDirect(requester, target, allowDecline, rx, ry, rz)
    if allowDecline and SF._ShrineUI and SF._ShrineUI.promptSummon then
        SF._ShrineUI.promptSummon(requester, target.ref, rx, ry, rz)
        return true, "Summon request sent to " .. target.name .. "."
    end
    teleportCharacterNear(target.ref, rx, ry, rz)
    return true, target.name .. " has been summoned!"
end

local function summonPlayer(requester, target, opts, rx, ry, rz)
    local allowDecline = resolveBool(opts.allowDecline, true)
    if isClient and isClient() and sendClientCommand then
        return relaySummon(requester, target, allowDecline, rx, ry, rz)
    end
    if target.ref then
        return summonPlayerDirect(requester, target, allowDecline, rx, ry, rz)
    end
    return false, "Unable to summon target."
end

function api.summonCharacter(requester, target, opts)
    if not requester or not target then return false, "No target selected." end
    opts = opts or {}
    local rx, ry, rz = requester:getX(), requester:getY(), math.floor(requester:getZ())
    if target.kind == "npc" then
        return summonNpc(target, opts, rx, ry, rz)
    end
    if target.kind == "player" then
        return summonPlayer(requester, target, opts, rx, ry, rz)
    end
    return false, "Unable to summon target."
end

-- Puts the functions above on sf. deps: SF_Shrines.lua's { log(event, fields), resolveNum(v, default),
-- resolveBool(v, default) }.
function Summon.setup(sf, deps)
    SF, log, resolveNum, resolveBool = sf, deps.log, deps.resolveNum, deps.resolveBool
    for name, fn in pairs(api) do
        SF[name] = fn
    end
end

return Summon
