-- Fading items: things a power leaves on the floor that the game would otherwise have taken away (a corpse's
-- belongings, which go when the corpse rots to bones or is removed) don't stay forever. Each is stamped as it's
-- dropped and removed once its time is up, on the clock of the game's corpse removal (the sandbox's Time Before
-- Corpse Removal, HoursForCorpseRemoval; 0 there: they never fade, as corpses never go). Removed as the game removes
-- corpses: while that part of the map is loaded (looked at every ten minutes of game time), or as it loads.
--
--   SF.dropFading(square, item, ox, oy, oz, opts)  drops the item on the square at that offset (as the game's
--                                        square:AddWorldInventoryItem, sent to every client), stamped to fade
--                                        unless it never fades (exempt, or the sandbox's 0). opts: hours (its time,
--                                        instead of the corpse removal's), tip (a translation key for its tooltip
--                                        line, instead of Tooltip_SF_Fading), source (for the log). Returns what
--                                        AddWorldInventoryItem does
--   SF.fadeHours()                       the time a fading item lasts, in hours (nil: never)
--   SF.isFadeExempt(item)                whether it's on the sandbox's list of things that never fade
--   SF.isFading(item)                    whether it lies where it was dropped, fading. Picked up, it's the player's:
--                                        dropped again it lies elsewhere and is an ordinary item (its stamp goes as
--                                        its square next loads)
--   SF.fadingTip(item)                   its tooltip line's translation key, while it's fading; else nil
--   SF.fadingTipKeys(item)               the keys of every line its stamp could have given, to take one off
--
-- The stamp is in the item's mod data (SFFade: { at = the world's age in hours when it goes, x, y, z = its square,
-- ox, oy = its offset on it, tip }), saved with it and sent with it to the clients, which show the tooltip line
-- (client/StyleFramework/SF_FadingTooltip.lua). Never when it'll go: only that it's fading. Only the side that keeps
-- the world (the server, or single player) removes anything.
local SF = require "StyleFramework/SF_API"

local KEY = "SFFade"
local SPOT = 0.01  -- how near its stamped offset an item must lie to be the one dropped there
local BATCH = 50   -- removals done in one tick at most

local tracked = {} -- item id -> { x, y, z }: fading items in loaded squares, where the world is kept
local due = {}     -- world items whose time is up, removed a few a tick (never inside the game's square loading)

local function log(event, fields)
    local parts = { "[StyleFramework]", event }
    local keys = {}
    for k in pairs(fields or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(fields[k]) end
    print(table.concat(parts, " "))
end

local function keepsWorld()
    return not (isClient and isClient())
end

local function worldHours()
    return getGameTime():getWorldAgeHours()
end

function SF.fadeHours()
    local hours = tonumber(SandboxVars and SandboxVars.HoursForCorpseRemoval)
    if not hours or hours <= 0 then return nil end
    return hours
end

-- The sandbox's list, as the game's own removal list is written: full types ("Base.Wallet") or bare names
-- ("Wallet"), separated by commas or semicolons.
local exemptText, exempt = nil, {}
local function exemptSet()
    local text = SandboxVars and SandboxVars.StyleFramework and SandboxVars.StyleFramework.FadingItemsExempt or ""
    if text ~= exemptText then
        exemptText, exempt = text, {}
        for entry in tostring(text):gmatch("[^,;]+") do
            local name = entry:match("^%s*(.-)%s*$")
            if name ~= "" then exempt[name] = true end
        end
    end
    return exempt
end

function SF.isFadeExempt(item)
    if not item then return false end
    local set = exemptSet()
    local fullType = item:getFullType()
    return set[fullType] == true or set[fullType:match("[^.]+$")] == true
end

local function stampOf(item)
    if item.hasModData and not item:hasModData() then return nil end
    local stamp = item:getModData()[KEY]
    return type(stamp) == "table" and tonumber(stamp.at) and stamp or nil
end

-- Whether the world item w lies where its stamp says it was dropped.
local function atSpot(w, stamp)
    local square = w and w:getSquare()
    return square ~= nil and square:getX() == stamp.x and square:getY() == stamp.y and square:getZ() == stamp.z
        and math.abs(w:getOffX() - (tonumber(stamp.ox) or -1)) < SPOT
        and math.abs(w:getOffY() - (tonumber(stamp.oy) or -1)) < SPOT
end

-- Picked up, an item can keep its world item, still naming the square and offset it lay at (the game's own pickup
-- doesn't always clear them), so it must be among the square's world items too.
function SF.isFading(item)
    local stamp = item and stampOf(item)
    local w = stamp and item:getWorldItem()
    if not (w and atSpot(w, stamp)) then return false end
    local list = w:getSquare():getWorldObjects()
    return list ~= nil and list:contains(w)
end

-- Every tooltip line a stamp could have given (the item's own, and the default): to take one off again.
function SF.fadingTipKeys(item)
    local stamp = item and stampOf(item)
    local keys = { "Tooltip_SF_Fading" }
    if stamp and type(stamp.tip) == "string" and stamp.tip ~= "" then keys[2] = stamp.tip end
    return keys
end

function SF.fadingTip(item)
    if not SF.isFading(item) then return nil end
    local tip = stampOf(item).tip
    return type(tip) == "string" and tip ~= "" and tip or "Tooltip_SF_Fading"
end

function SF.dropFading(square, item, ox, oy, oz, opts)
    if not (square and item) then return nil end
    opts = opts or {}
    local hours = tonumber(opts.hours) or SF.fadeHours()
    local fades = hours ~= nil and hours > 0 and not SF.isFadeExempt(item)
    if fades then
        -- Stamped before it's dropped: dropping it sends the whole item, stamp and all, to the clients.
        item:getModData()[KEY] = { at = worldHours() + hours, x = square:getX(), y = square:getY(),
            z = square:getZ(), ox = ox, oy = oy, tip = opts.tip }
    end
    local dropped = square:AddWorldInventoryItem(item, ox, oy, oz or 0)
    if fades then tracked[item:getID()] = { square:getX(), square:getY(), square:getZ() } end
    return dropped
end

-- Removing --------------------------------------------------------------------------------------------------------

local function removeNow(w)
    local square, item = w:getSquare(), w:getItem()
    if not (square and item) then return false end
    square:transmitRemoveItemFromSquare(w)
    w:removeFromWorld()
    w:removeFromSquare()
    item:setWorldItem(nil)
    log("faded", { item = item:getFullType(), x = square:getX(), y = square:getY(), z = square:getZ() })
    return true
end

-- A square's world items, looked at: a fading one past its time is due; one still fading is tracked; one that was
-- picked up and dropped somewhere else loses its stamp.
local function look(square, now)
    local list = square and square:getWorldObjects()
    if not list or list:size() == 0 then return end
    for i = 0, list:size() - 1 do
        local w = list:get(i)
        local item = w and w:getItem()
        local stamp = item and stampOf(item)
        if stamp then
            if not atSpot(w, stamp) then
                item:getModData()[KEY] = nil
            elseif now >= stamp.at then
                due[#due + 1] = w
                tracked[item:getID()] = nil
            else
                tracked[item:getID()] = { stamp.x, stamp.y, stamp.z }
            end
        end
    end
end

local function onLoadSquare(square)
    if keepsWorld() then look(square, worldHours()) end
end

-- Every ten minutes of game time: the tracked items' squares, looked at again (one gone from its square, or its
-- square no longer loaded, is forgotten until it loads again).
local function everyTenMinutes()
    if not keepsWorld() then return end
    local cell, now, seen = getCell(), worldHours(), {}
    local spots = {}
    for id, spot in pairs(tracked) do spots[#spots + 1] = { id, spot } end
    for _, entry in ipairs(spots) do
        local spot = entry[2]
        local k = spot[1] .. "," .. spot[2] .. "," .. spot[3]
        tracked[entry[1]] = nil
        if not seen[k] then
            seen[k] = true
            look(cell and cell:getGridSquare(spot[1], spot[2], spot[3]), now)
        end
    end
end

local function onTick()
    if #due == 0 then return end
    local n = math.min(#due, BATCH)
    for i = 1, n do pcall(removeNow, due[i]) end
    local rest = {}
    for i = n + 1, #due do rest[#rest + 1] = due[i] end
    due = rest
end

SF._Fading = { look = look, load = onLoadSquare, everyTenMinutes = everyTenMinutes, tick = onTick, KEY = KEY,
    tracked = function() return tracked end, due = function() return due end }

if Events then
    if Events.LoadGridsquare then Events.LoadGridsquare.Add(onLoadSquare) end
    if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(everyTenMinutes) end
    if Events.OnTick then Events.OnTick.Add(onTick) end
end

return SF
