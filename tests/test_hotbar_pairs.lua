-- Paired hotbar slots (client/StyleFramework/SF_HotbarPairs.lua): pairing, refusing what can't be held together,
-- the hotbar key equipping both or putting both away, an unpaired item left to the game, the menu and the icon.
-- Loaded by tests/offline.lua (T: check, Item, Player, here). Stubs the game's hotbar, timed actions, context menu
-- and getText; every global it sets is put back.
return function(T)
    local check, Item = T.check, T.Item
    local names = { "ISHotbar", "ISTimedActionQueue", "ISEquipWeaponAction", "ISUnequipAction",
        "ISInventoryPaneContextMenu", "getPlayerHotbar", "getText", "getSpecificPlayer", "ISToolTip", "instanceof",
        "getPlayerData" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end

    local ok, err = pcall(function()
        local queued, vanilla = {}, {}
        ISTimedActionQueue = { add = function(a) queued[#queued + 1] = a end }
        ISEquipWeaponAction = { new = function(_, _, item, _, primary, twoHands)
            return { kind = "equip", item = item, primary = primary, twoHands = twoHands }
        end }
        ISUnequipAction = { new = function(_, _, item) return { kind = "unequip", item = item } end }
        ISInventoryPaneContextMenu = { transferIfNeeded = function() end }
        getText = function(key, a) return a and (key .. ":" .. a) or key end
        ISToolTip = { new = function() return {} end }
        getPlayerData = function() return nil end
        local realInstanceof = saved.instanceof
        instanceof = function(o, class)
            if class == "InventoryItem" then return type(o) == "table" and o.getFullType ~= nil end
            if class == "InventoryContainer" then return type(o) == "table" and o.bag == true end
            return realInstanceof(o, class)
        end
        local drawn = {}
        ISHotbar = {}
        function ISHotbar:equipItem(item) vanilla[#vanilla + 1] = item end
        function ISHotbar:render() end
        function ISHotbar:isVisible() return true end
        function ISHotbar:drawRect() end
        function ISHotbar:drawTextureScaledAspect(tex, x, y) drawn[#drawn + 1] = { tex = tex, x = x, y = y } end

        local function Held(name, opts)
            local it = Item("Test." .. name, { weapon = true, twoHand = opts and opts.twoHand, name = name })
            it.slot = opts and opts.slot or -1
            function it:getAttachedSlot() return self.slot end
            function it:isRequiresEquippedBothHands() return opts and opts.bothHands == true end
            function it:canBeActivated() return false end
            function it:isBroken() return false end
            function it:getTexture() return "tex:" .. name end
            return it
        end
        local staff, librem = Held("Staff", { slot = 1, twoHand = true }), Held("Librem")
        local spear, crowbar = Held("Spear", { twoHand = true, bothHands = true }), Held("Crowbar", { slot = 2 })
        local bag = Held("Bag")
        bag.bag = true

        local p = T.Player(0)
        p.inventory = { staff, librem, spear, crowbar, bag }
        function p:getPlayerNum() return 0 end
        function p:getInventory()
            local inv = self.inventory
            return { getItemWithIDRecursiv = function(_, id)
                    for _, it in ipairs(inv) do if it:getID() == id then return it end end
                end,
                getItems = function() return { size = function() return #inv end,
                    get = function(_, i) return inv[i + 1] end } end,
                setDrawDirty = function() end }
        end
        function p:setPrimaryHandItem(it) self.primary = it end
        function p:setSecondaryHandItem(it) self.secondary = it end
        local bar = { chr = p, availableSlot = { {}, {} }, attachedItems = { staff, crowbar }, margins = 2,
            slotWidth = 60, slotPad = 4, slotHeight = 60 }
        function bar:isInHotbar(it) return it == staff or it == crowbar end
        setmetatable(bar, { __index = ISHotbar })
        getPlayerHotbar = function() return bar end
        getSpecificPlayer = function() return p end

        dofile(T.here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/StyleFramework/"
            .. "SF_HotbarPairs.lua")
        local SF = T.SF

        check(ISHotbar.sfPairsInstalled == true, "hotbar pairs: installed on the game's hotbar as it loads")
        check(select(2, SF.setHotbarPair(p, staff, spear)) == "UI_SF_Pair_TwoHanded"
            and select(2, SF.setHotbarPair(p, spear, staff)) == "UI_SF_Pair_TwoHanded",
            "hotbar pairs: nothing that requires both hands")
        check(select(2, SF.setHotbarPair(p, staff, staff)) == "UI_SF_Pair_Itself", "hotbar pairs: not with itself")
        check(select(2, SF.setHotbarPair(p, staff, bag)) == "UI_SF_Pair_NotHeld", "hotbar pairs: not a bag")
        check(SF.hotbarPartner(p, staff) == nil, "hotbar pairs: none until made")

        -- Unpaired, the key is the game's.
        bar:equipItem(crowbar)
        check(vanilla[1] == crowbar and #queued == 0, "hotbar pairs: an unpaired item is left to the game")

        check(SF.setHotbarPair(p, staff, librem) and SF.hotbarPartner(p, staff) == librem,
            "hotbar pairs: a staff (two-handed, but held in one) pairs with a librem")
        check(p.modData.SFHotbarPairs[tostring(staff:getID())] == librem:getID(),
            "hotbar pairs: kept in the player's mod data by id")

        -- Empty hands: both are equipped, the staff in the main hand.
        queued = {}
        bar:equipItem(staff)
        check(#vanilla == 1 and #queued == 2 and queued[1].item == staff and queued[1].primary == true
            and queued[2].item == librem and queued[2].primary == false and not queued[1].twoHands,
            "hotbar pairs: the key equips both, the staff in the main hand and the librem in the other")

        -- The crowbar (a hotbar item) in hand goes back on the hotbar first; a torch-like thing not from it is
        -- simply replaced.
        queued, p.primary, p.secondary = {}, crowbar, nil
        bar:equipItem(staff)
        check(#queued == 3 and queued[1].kind == "unequip" and queued[1].item == crowbar,
            "hotbar pairs: a hotbar item in hand goes back on the hotbar first")
        local torch = Held("Torch")
        queued, p.primary, p.secondary = {}, nil, torch
        bar:equipItem(staff)
        check(#queued == 2 and queued[1].kind == "equip", "hotbar pairs: anything else in hand is just replaced")

        -- Held the wrong way round: both are swapped into place.
        queued, p.primary, p.secondary = {}, librem, staff
        bar:equipItem(staff)
        check(#queued == 2 and queued[1].item == staff and queued[1].primary and queued[2].item == librem
            and not queued[2].primary, "hotbar pairs: held the other way round, they're put the right way")

        -- One already in place: only the other is equipped.
        queued, p.primary, p.secondary = {}, staff, nil
        bar:equipItem(staff)
        check(#queued == 1 and queued[1].item == librem, "hotbar pairs: the staff in hand already: only the librem")

        -- Both in hand: the key puts both away.
        queued, p.primary, p.secondary = {}, staff, librem
        bar:equipItem(staff)
        check(#queued == 2 and queued[1].kind == "unequip" and queued[1].item == staff
            and queued[2].kind == "unequip" and queued[2].item == librem,
            "hotbar pairs: with both in hand, the key puts both away")

        -- The partner gone (dropped, traded): the key is the game's again.
        p.inventory = { staff, crowbar }
        p.primary, p.secondary, queued = nil, nil, {}
        bar:equipItem(staff)
        check(SF.hotbarPartner(p, staff) == nil and vanilla[2] == staff and #queued == 0,
            "hotbar pairs: with the partner no longer carried, the staff alone, as the game does")
        p.inventory = { staff, librem, spear, crowbar, bag }

        -- The icon: the librem's, in the corner of the staff's slot (slot 1), none for the crowbar's.
        bar:render()
        check(#drawn == 1 and drawn[1].tex == "tex:Librem" and drawn[1].x < 2 + 60,
            "hotbar pairs: the partner's icon is drawn in its item's slot")

        -- The menu: on a hotbar item, the candidates (not itself, nothing two-handed, no bag) and an unpair.
        local function Menu()
            local m = { options = {} }
            function m:addOption(name, target, fn)
                local o = { name = name, target = target, fn = fn }
                self.options[#self.options + 1] = o
                return o
            end
            function m:getNew() return Menu() end
            function m:addSubMenu(o, sub) o.sub = sub end
            return m
        end
        local menu = Menu()
        SF._HotbarPairs.fillMenu(0, menu, { staff })
        local unpair, with = menu.options[1], menu.options[2]
        local listed = {}
        for _, o in ipairs(with and with.sub and with.sub.options or {}) do listed[#listed + 1] = o.name end
        check(unpair and unpair.name == "UI_SF_Pair_Undo:Librem" and with.name == "UI_SF_Pair_With",
            "hotbar pairs: the menu offers to unpair and to pair")
        check(table.concat(listed, ",") == "Crowbar,Librem", "hotbar pairs: the candidates are the one-handed things"
            .. " carried (" .. table.concat(listed, ",") .. ")")
        unpair.fn(p)
        check(SF.hotbarPartner(p, staff) == nil, "hotbar pairs: unpairing undoes it")
        with.sub.options[1].fn(p)
        check(SF.hotbarPartner(p, staff) == crowbar, "hotbar pairs: picking from the menu pairs them")
        menu = Menu()
        SF._HotbarPairs.fillMenu(0, menu, { librem })
        check(#menu.options == 0, "hotbar pairs: no menu for an item that isn't on the hotbar")
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    if not ok then error(err, 0) end
end
