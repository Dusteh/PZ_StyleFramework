-- Paired hotbar slots: an item on the hotbar can be paired with another the player carries, and its key then puts
-- both in hand: the hotbar item in the main hand, its partner in the other (a Staff and its Librem, a sword and a
-- Casting Charm). Pressed again with both in hand, it puts both away. The pair is made and undone from the item's
-- context menu (on the hotbar or in the inventory: "Pair in hand with..."), and the hotbar shows the partner's icon in
-- the slot's corner. Neither item may require both hands (a two-handed weapon held in one is fine).
--
--   SF.hotbarPartner(player, item)       the item paired with this one, if the player still carries it
--   SF.setHotbarPair(player, item, partner)  pairs them (partner nil: unpairs); false and a reason when it can't
--   SF.canPairInHand(item, partner)      whether the two can be held together: true, or false and a reason
--   SF.equipPair(player, item)           what the hotbar key does for a paired item: queues the equips (or the
--                                        putting away) and returns true; false when the item has no partner here
--
-- The pairs are kept in the player's mod data (SFHotbarPairs: item id -> partner id), which the game sends to the
-- server as it does the hotbar's own layout; the equips are the game's own timed actions, which it syncs.
local SF = require "StyleFramework/SF_API"

local Pairs = {}
SF._HotbarPairs = Pairs

local KEY = "SFHotbarPairs"

local function log(event, fields)
    local parts = { "[StyleFramework]", event }
    local keys = {}
    for k in pairs(fields or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(fields[k]) end
    print(table.concat(parts, " "))
end

local function pairsOf(player, create)
    local modData = player:getModData()
    if create and type(modData[KEY]) ~= "table" then modData[KEY] = {} end
    return type(modData[KEY]) == "table" and modData[KEY] or nil
end

local function save(player)
    if isClient and isClient() and player.transmitModData then player:transmitModData() end
end

-- The item with this id that the player has: in their hands, or anywhere in what they carry.
local function carried(player, id)
    if not id then return nil end
    for _, item in ipairs({ player:getPrimaryHandItem() or false, player:getSecondaryHandItem() or false }) do
        if item and item:getID() == id then return item end
    end
    local inv = player:getInventory()
    if inv.getItemWithIDRecursiv then return inv:getItemWithIDRecursiv(id) end
    return inv:getItemById(id)
end

-- Only an item that must have both hands is refused: a two-handed weapon (the Staff, a katana) may be held in one, as
-- the game lets it be beside a torch.
local function bothHands(item)
    return item:isRequiresEquippedBothHands() == true
end

function SF.canPairInHand(item, partner)
    if not (item and partner) then return false, "UI_SF_Pair_Nothing" end
    if item == partner or item:getID() == partner:getID() then return false, "UI_SF_Pair_Itself" end
    if bothHands(item) or bothHands(partner) then return false, "UI_SF_Pair_TwoHanded" end
    if instanceof(item, "InventoryContainer") or instanceof(partner, "InventoryContainer") then
        return false, "UI_SF_Pair_NotHeld"
    end
    return true
end

function SF.hotbarPartner(player, item)
    local list = player and item and pairsOf(player, false)
    local id = list and list[tostring(item:getID())]
    local partner = id and carried(player, tonumber(id))
    if partner and SF.canPairInHand(item, partner) then return partner end
    return nil
end

function SF.setHotbarPair(player, item, partner)
    if not (player and item) then return false, "UI_SF_Pair_Nothing" end
    if partner then
        local ok, why = SF.canPairInHand(item, partner)
        if not ok then return false, why end
    end
    pairsOf(player, true)[tostring(item:getID())] = partner and partner:getID() or nil
    save(player)
    log("hotbar_pair", { item = item:getFullType(), partner = partner and partner:getFullType() or "none" })
    return true
end

local function equip(player, item, primary)
    ISInventoryPaneContextMenu.transferIfNeeded(player, item)
    ISTimedActionQueue.add(ISEquipWeaponAction:new(player, item, 20, primary, false))
end

function SF.equipPair(player, item)
    local partner = SF.hotbarPartner(player, item)
    if not partner then return false end
    local main, off = player:getPrimaryHandItem(), player:getSecondaryHandItem()
    if main == item and off == partner then -- held as a pair: both go away
        ISTimedActionQueue.add(ISUnequipAction:new(player, item, 20))
        ISTimedActionQueue.add(ISUnequipAction:new(player, partner, 20))
        log("hotbar_pair_away", { item = item:getFullType(), partner = partner:getFullType() })
        return true
    end
    -- What's in hand from the hotbar goes back on it first, as the game's hotbar does; anything else the equips
    -- replace.
    local bar = getPlayerHotbar and getPlayerHotbar(player:getPlayerNum())
    for _, held in ipairs({ main or false, off ~= main and off or false }) do
        if held and held ~= item and held ~= partner and bar and bar:isInHotbar(held) then
            ISTimedActionQueue.add(ISUnequipAction:new(player, held, 20))
        end
    end
    if main ~= item or off == item then equip(player, item, true) end
    if off ~= partner then equip(player, partner, false) end
    log("hotbar_pair_equip", { item = item:getFullType(), partner = partner:getFullType() })
    return true
end

-- The hotbar ------------------------------------------------------------------------------------------------------

function Pairs.install()
    if not ISHotbar or ISHotbar.sfPairsInstalled then return false end
    ISHotbar.sfPairsInstalled = true
    local equipItem, render = ISHotbar.equipItem, ISHotbar.render
    function ISHotbar:equipItem(item)
        if SF.equipPair(self.chr, item) then
            self.chr:getInventory():setDrawDirty(true)
            local data = getPlayerData and getPlayerData(self.chr:getPlayerNum())
            if data and data.playerInventory then data.playerInventory:refreshBackpacks() end
            return
        end
        return equipItem(self, item)
    end
    -- The partner's icon, small, in the corner of its item's slot.
    function ISHotbar:render()
        render(self)
        if not self:isVisible() then return end
        for i in pairs(self.availableSlot) do
            local item = self.attachedItems[i]
            local partner = item and SF.hotbarPartner(self.chr, item)
            local tex = partner and partner:getTexture()
            if tex then
                local x = self.margins + 1 + (i - 1) * (self.slotWidth + self.slotPad)
                local size = math.floor(self.slotHeight * 0.45)
                local y = self.margins + 1 + self.slotHeight - size - 2
                self:drawRect(x + 2, y, size, size, 0.55, 0, 0, 0)
                self:drawTextureScaledAspect(tex, x + 2, y, size, size, 1, 1, 1, 1)
            end
        end
    end
    log("hotbar_pairs_installed", {})
    return true
end

-- The context menu ------------------------------------------------------------------------------------------------

-- What could go in the other hand: weapons and lights the player carries, not the item itself.
local function candidates(player, item)
    local out, seen = {}, {}
    local function consider(other)
        if not other or seen[other] then return end
        seen[other] = true
        local held = instanceof(other, "HandWeapon") or other:canBeActivated()
        if held and not other:isBroken() and SF.canPairInHand(item, other) then out[#out + 1] = other end
    end
    consider(player:getPrimaryHandItem())
    consider(player:getSecondaryHandItem())
    local items = player:getInventory():getItems()
    for i = 0, items:size() - 1 do consider(items:get(i)) end
    table.sort(out, function(a, b) return a:getDisplayName() < b:getDisplayName() end)
    return out
end

function Pairs.fillMenu(playerNum, context, items)
    local player = getSpecificPlayer(playerNum)
    local item = items and items[1]
    if type(item) == "table" and item.items then item = item.items[1] end
    if not (player and item and #items == 1) or not instanceof(item, "InventoryItem") then return end
    if item:getAttachedSlot() == -1 or bothHands(item) then return end -- only an item on the hotbar
    local partner = SF.hotbarPartner(player, item)
    if partner then
        context:addOption(getText("UI_SF_Pair_Undo", partner:getDisplayName()), player, function(p)
            SF.setHotbarPair(p, item, nil)
        end)
    end
    local list = candidates(player, item)
    local option = context:addOption(getText("UI_SF_Pair_With"), nil)
    if #list == 0 then
        option.notAvailable = true
        local tip = ISToolTip:new()
        tip.description = getText("UI_SF_Pair_None")
        option.toolTip = tip
        return
    end
    local sub = context:getNew(context)
    context:addSubMenu(option, sub)
    for _, other in ipairs(list) do
        local o = sub:addOption(other:getDisplayName(), player, function(p) SF.setHotbarPair(p, item, other) end)
        o.itemForTexture = other
        if other == partner then o.notAvailable = true end
    end
end

Pairs.install() -- the game's hotbar is loaded before mods; once more at game start in case it wasn't
if Events then
    if Events.OnGameStart then Events.OnGameStart.Add(Pairs.install) end
    if Events.OnFillInventoryObjectContextMenu then
        Events.OnFillInventoryObjectContextMenu.Add(Pairs.fillMenu)
    end
end

return SF
