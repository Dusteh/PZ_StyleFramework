-- Credit for what powers do: a zombie an ability kills counts in its caster's Zombies Killed, and each body it
-- strikes counts towards their Favourite Weapon, for the weapon in their hands (an artifact, a Photon Sword), as a
-- swing of it would. The game does neither by itself: Kill() never counts a kill (its own weapon and car hits add
-- it themselves), and the favourite weapon is a hit count the game keeps for weapon hits only
-- (XpUpdate.onWeaponHitXp: the player's mod data "Fav:<weapon's name>").
--
--   SF.creditItem(attacker)              the weapon credited: in their main hand, else the other; nil for bare hands
--   SF.creditHit(attacker, c, killed, opts)  credits one strike on c, and its kill when killed. Only for a real
--                                        player, and never for a strike on a player. opts.noFavourite: the weapon's
--                                        own hit was counted already (a bonus on that hit, say)
--   SF.killCharacter(attacker, c, opts)  c:Kill(attacker), and the kill credited to the attacker (false: dead already)
--
-- On the world's side (the server, or single player), the credit is kept there and passed to the attacker's own
-- client, whose copy the character screen shows and which is saved with them.
local SF = require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Combat"

local CREDIT = "sf:credit"
local crediting = false -- true while the world's side credits someone: a client can't ask for credit

local function log(event, fields)
    local parts = { "[StyleFramework]", event }
    local keys = {}
    for k in pairs(fields or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(fields[k]) end
    print(table.concat(parts, " "))
end

function SF.creditItem(attacker)
    if not (attacker and attacker.getPrimaryHandItem and attacker.getSecondaryHandItem) then return nil end
    for _, item in ipairs({ attacker:getPrimaryHandItem() or false, attacker:getSecondaryHandItem() or false }) do
        if item and instanceof(item, "HandWeapon") and not (item.getType and item:getType() == "BareHands") then
            return item
        end
    end
    return nil
end

local function itemName(item)
    local script = item and item.getScriptItem and item:getScriptItem()
    local name = script and script.getDisplayName and script:getDisplayName()
        or item and item.getDisplayName and item:getDisplayName() or nil
    return type(name) == "string" and #name <= 64 and name and #name <= 64 and name or nil
end

-- Adds to the character's own counts (on this side).
local function add(attacker, kill, favourite)
    if kill and attacker.setZombieKills and attacker.getZombieKills then
        attacker:setZombieKills(attacker:getZombieKills() + 1)
    end
    if favourite and attacker.getModData then
        local modData = attacker:getModData()
        local key = "Fav:" .. favourite
        modData[key] = (tonumber(modData[key]) or 0) + 1
    end
end

function SF.creditHit(attacker, c, killed, opts)
    if not (attacker and c) or not SF.isRealPlayer(attacker) or SF.isRealPlayer(c) or attacker == c then
        return false
    end
    local kill = killed == true and instanceof(c, "IsoZombie") and not SF.isAnimal(c)
    local favourite = not (opts and opts.noFavourite) and itemName(SF.creditItem(attacker)) or nil
    if not (kill or favourite) then return false end
    add(attacker, kill, favourite)
    log("credit", { kill = kill, weapon = favourite or "none" })
    if isServer and isServer() then -- the attacker's client keeps its own copy
        -- No target: the body may be gone already, and two strikes on one body in a moment both count.
        crediting = true
        SF.runEffect(attacker, CREDIT, nil, { kill = kill, fav = favourite or "" })
        crediting = false
    end
    return true
end

function SF.killCharacter(attacker, c, opts)
    if not c then return false end
    if c:isDead() then return false end
    c:Kill(attacker)
    if attacker then SF.creditHit(attacker, c, true, opts) end
    return true
end

SF.registerEffect(CREDIT, {
    range = 100, waitForServer = true,
    server = function() return crediting end,
    show = function(caster, _, _, data)
        if not (caster and caster:isLocalPlayer() and isClient and isClient()) then return end
        add(caster, data.kill == true, data.fav ~= "" and data.fav or nil)
    end })

return SF
