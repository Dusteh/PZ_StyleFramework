-- The loadout: a snapshot of what a character holds and wears, and the few states styles care about. Styles are
-- matched against it (SF_Match.lua), and the selector re-resolves when its signature changes.
--
-- A loadout is a plain table:
--   primary, secondary   the hand items (nil when empty); a two-handed grip has the same item in both
--   twoHanded            both hands hold the same item
--   oneHanded            something in the main hand, nothing in the off hand
--   offHanded            an item of its own in the off hand (a torch, a second weapon; with nothing in the main
--                        hand too)
--   emptyHanded          nothing in either hand
--   worn                 { ["base:right_ringfinger"] = item, ... }: worn items by body location id
--   aiming, sneaking, inVehicle
--   signature            a string that changes whenever any of the above does
local Loadout = {}

local function itemKey(item)
    if not item then
        return "-"
    end
    return tostring(item:getID())
end

function Loadout.take(character)
    local primary = character:getPrimaryHandItem()
    local secondary = character:getSecondaryHandItem()
    local loadout = {
        primary = primary,
        secondary = secondary,
        twoHanded = primary ~= nil and primary == secondary,
        oneHanded = primary ~= nil and secondary == nil,
        offHanded = secondary ~= nil and secondary ~= primary,
        emptyHanded = primary == nil and secondary == nil,
        worn = {},
        aiming = character:isAiming() == true,
        sneaking = character:isSneaking() == true,
        inVehicle = character:getVehicle() ~= nil,
    }
    -- The signature lists worn items in the game's own order, which is stable while nothing changes.
    local parts = { itemKey(primary), itemKey(secondary) }
    local wornItems = character:getWornItems()
    if wornItems then
        for i = 0, wornItems:size() - 1 do
            local worn = wornItems:get(i)
            local item = worn:getItem()
            if item then
                local location = tostring(worn:getLocation())
                loadout.worn[location] = item
                parts[#parts + 1] = location .. "=" .. itemKey(item)
            end
        end
    end
    parts[#parts + 1] = (loadout.aiming and "A" or "a") .. (loadout.sneaking and "S" or "s") ..
        (loadout.inVehicle and "V" or "v")
    loadout.signature = table.concat(parts, ",")
    return loadout
end

return Loadout
