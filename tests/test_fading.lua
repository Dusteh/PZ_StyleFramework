-- Fading items (SF_FadingItems.lua, client SF_FadingTooltip.lua): dropped stamped on the corpse removal clock, the
-- sandbox's list never fading, removed once their time is up (as their square loads, or every ten minutes while
-- it's loaded, a few a tick), forgotten once picked up, never removed by a client; and the tooltip line, on while
-- fading and off again after. Loaded by tests/offline.lua (T: check, Item, here). Stubs SandboxVars,
-- getGameTime, getCell, isClient, ISToolTipInv; every global it sets is put back.
return function(T)
    local check = T.check
    local names = { "getGameTime", "getCell", "isClient", "ISToolTipInv" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local savedVars = SandboxVars
    local SF = require "StyleFramework/SF_FadingItems"
    local F = SF._Fading

    local ok, err = pcall(function()
        local hours = 100
        getGameTime = function() return { getWorldAgeHours = function() return hours end } end
        isClient = function() return false end
        SandboxVars = { HoursForCorpseRemoval = 216, StyleFramework = { FadingItemsExempt = "" } }

        local function list(t)
            return { size = function() return #t end, get = function(_, i) return t[i + 1] end,
                contains = function(_, v) for _, o in ipairs(t) do if o == v then return true end end return false end }
        end
        local squares, removed = {}, {}
        local function Square(x, y, z)
            local sq = { x = x, y = y, z = z, objects = {} }
            function sq:getX() return self.x end
            function sq:getY() return self.y end
            function sq:getZ() return self.z end
            function sq:getWorldObjects() return list(self.objects) end
            function sq:AddWorldInventoryItem(item, ox, oy)
                local w = { item = item, sq = self }
                w.getItem = function() return item end
                w.getSquare = function() return w.sq end
                w.getOffX = function() return ox end
                w.getOffY = function() return oy end
                w.removeFromWorld = function() end
                w.removeFromSquare = function() w.sq = nil end
                self.objects[#self.objects + 1] = w
                item.world = w
                item.stampedAtDrop = item:getModData().SFFade ~= nil
                return item
            end
            function sq:transmitRemoveItemFromSquare(w)
                for i, o in ipairs(self.objects) do if o == w then table.remove(self.objects, i) end end
                removed[#removed + 1] = w.item
            end
            squares[x .. "," .. y .. "," .. z] = sq
            return sq
        end
        local unloaded = {}
        getCell = function()
            return { getGridSquare = function(_, x, y, z)
                local k = x .. "," .. y .. "," .. z
                return not unloaded[k] and squares[k] or nil
            end }
        end
        local function Thing(fullType, tooltip)
            local it = T.Item(fullType)
            function it:getWorldItem() return self.world end
            function it:setWorldItem(w) self.world = w end
            function it:hasModData() return next(self.modData) ~= nil end -- luacheck: ignore 143
            function it:getTooltip() return self.tooltip end
            function it:setTooltip(text) self.tooltip = text end
            it.tooltip = tooltip
            function it:getScriptItem() return { getTooltip = function() return tooltip end } end
            return it
        end
        -- As the game can: off the square, but still holding its world item, which still names the square.
        local function pickUp(it)
            local w = it.world
            local square = w.sq
            square:transmitRemoveItemFromSquare(w)
            removed[#removed] = nil
            w.sq = square
        end

        local function hooked(event, fn)
            for _, f in ipairs(Events[event].fns) do if f == fn then return true end end
            return false
        end
        check(hooked("LoadGridsquare", F.load) and hooked("EveryTenMinutes", F.everyTenMinutes)
            and hooked("OnTick", F.tick), "fading: on the game's square loading, ten minutes and ticks")
        check(SF.fadeHours() == 216, "fading: lasts the corpse removal time")
        local sq = Square(10, 20, 0)
        local knife = Thing("Base.KitchenKnife")
        SF.dropFading(sq, knife, 0.3, 0.6, 0)
        local stamp = knife.modData.SFFade
        check(knife.stampedAtDrop and stamp and stamp.at == 316 and stamp.x == 10 and stamp.ox == 0.3,
            "fading: stamped before it's dropped, so the clients get it, to go at now + 216 h")
        check(F.tracked()[knife:getID()] ~= nil, "fading: tracked once dropped")
        check(SF.isFading(knife) and SF.fadingTip(knife) == "Tooltip_SF_Fading", "fading: fading where it lies, "
            .. "with the default tooltip line")

        local wallet = Thing("Base.Wallet")
        SF.dropFading(sq, wallet, 0.5, 0.5, 0, { tip = "Tooltip_Mine", hours = 2 })
        check(wallet.modData.SFFade.at == 102 and SF.fadingTip(wallet) == "Tooltip_Mine",
            "fading: a caller's own time and tooltip line")

        SandboxVars.StyleFramework.FadingItemsExempt = " Base.Bag_Schoolbag ;Hammer, "
        local bag, hammer, pen = Thing("Base.Bag_Schoolbag"), Thing("Base.Hammer"), Thing("Base.Pen")
        for _, it in ipairs({ bag, hammer, pen }) do SF.dropFading(sq, it, 0.1, 0.1, 0) end
        check(not bag.modData.SFFade and not hammer.modData.SFFade and pen.modData.SFFade,
            "fading: the sandbox list (full types or names, commas or semicolons) never fades")
        check(bag.world ~= nil and not SF.isFading(bag), "fading: an exempt one is still dropped, as an ordinary item")
        SandboxVars.StyleFramework.FadingItemsExempt = ""

        SandboxVars.HoursForCorpseRemoval = 0
        local cup = Thing("Base.Mugl")
        SF.dropFading(sq, cup, 0.2, 0.2, 0)
        check(SF.fadeHours() == nil and not cup.modData.SFFade and cup.world, "fading: corpse removal 0, never fades")
        SandboxVars.HoursForCorpseRemoval = 216

        -- Picked up: not fading (no tooltip line); dropped again elsewhere on the square, still not, and its stamp
        -- goes as the square's looked at.
        pickUp(pen)
        check(not SF.isFading(pen) and SF.fadingTip(pen) == nil, "fading: picked up, it isn't fading, though it "
            .. "still holds a world item naming the spot")
        sq:AddWorldInventoryItem(pen, 0.8, 0.9, 0)
        check(not SF.isFading(pen), "fading: dropped again elsewhere, it isn't the one left there")
        F.look(sq, hours)
        check(pen.modData.SFFade == nil, "fading: and its stamp goes as the square's looked at")

        -- Time passes: the wallet (2 h) is due as the square loads, removed in the next tick; the knife isn't.
        hours = 103
        removed = {}
        F.load(sq)
        check(#F.due() == 1 and #removed == 0, "fading: past its time as the square loads, due (not removed inside "
            .. "the game's loading)")
        local lying = wallet.world
        local printed, printWas = {}, print
        print = function(line) printed[#printed + 1] = tostring(line) end
        F.tick()
        print = printWas
        check(#removed == 1 and removed[1] == wallet and lying.sq == nil and wallet:getWorldItem() == nil,
            "fading: removed the next tick, and sent to the clients")
        check(knife.world.sq == sq, "fading: the knife, not yet")
        check(printed[1] and printed[1]:find("faded item=Base.Wallet x=10 y=20 z=0", 1, true), "fading: logged ("
            .. tostring(printed[1]) .. ")")

        -- Ten minutes on, past the knife's time: removed while its square is loaded.
        hours = 400
        removed = {}
        F.everyTenMinutes()
        F.tick()
        check(#removed == 1 and removed[1] == knife, "fading: removed while its square is loaded, every ten minutes")

        -- A tracked item whose square has unloaded is forgotten until it loads again; then it goes.
        local far = Square(99, 99, 0)
        local spoon = Thing("Base.Spoon")
        SF.dropFading(far, spoon, 0.4, 0.4, 0)
        unloaded["99,99,0"] = true
        hours = 700
        removed = {}
        F.everyTenMinutes()
        F.tick()
        check(#removed == 0 and F.tracked()[spoon:getID()] == nil, "fading: its square unloaded, forgotten for now")
        unloaded["99,99,0"] = nil
        F.load(far)
        F.tick()
        check(#removed == 1 and removed[1] == spoon, "fading: and removed as the square loads again")

        -- A client never removes anything.
        isClient = function() return true end
        local rag = Thing("Base.RippedSheets")
        SF.dropFading(far, rag, 0.6, 0.6, 0, { hours = 1 })
        hours = 800
        removed = {}
        F.load(far)
        F.everyTenMinutes()
        F.tick()
        check(#removed == 0, "fading: a client removes nothing")
        isClient = function() return false end

        -- Many at once: a few a tick.
        local lots = Square(50, 50, 0)
        for i = 1, 60 do SF.dropFading(lots, Thing("Base.Receipt"), i / 100, 0.5, 0, { hours = 1 }) end
        hours = 900
        removed = {}
        F.load(lots)
        F.tick()
        local first = #removed
        F.tick()
        check(first == 50 and #removed == 60, "fading: at most 50 removed a tick (" .. first .. ", then "
            .. #removed .. ")")

        -- The tooltip line.
        ISToolTipInv = { setItem = function(self, item) self.shown = item and item:getTooltip() end }
        dofile(T.here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/StyleFramework/"
            .. "SF_FadingTooltip.lua")
        local Tip = SF._FadingTooltip
        check(Tip.install() and not Tip.install(), "fading tooltip: installed once on the game's tooltip")
        hours = 1000
        local book = Thing("Base.Book", "Tooltip_Book")
        SF.dropFading(lots, book, 0.5, 0.25, 0)
        local card = setmetatable({}, { __index = ISToolTipInv })
        card:setItem(book)
        check(card.shown == "Tooltip_Book Tooltip_SF_Fading", "fading tooltip: the item's own, then the line ("
            .. tostring(card.shown) .. ")")
        card:setItem(book)
        check(card.shown == "Tooltip_Book Tooltip_SF_Fading", "fading tooltip: never twice")
        pickUp(book)
        card:setItem(book)
        check(card.shown == "Tooltip_Book", "fading tooltip: picked up, the line's gone")
        -- A line this session never added (kept over a reload): taken off once it's picked up.
        local kept = Thing("Base.Comb", "Tooltip_Comb")
        SF.dropFading(lots, kept, 0.9, 0.25, 0, { tip = "Tooltip_AWK_RestFading" })
        kept.tooltip = "Tooltip_Comb Tooltip_AWK_RestFading"
        pickUp(kept)
        card:setItem(kept)
        check(card.shown == "Tooltip_Comb", "fading tooltip: a line kept from before is taken off once picked up ("
            .. tostring(card.shown) .. ")")
        local bare = Thing("Base.Rag")
        SF.dropFading(lots, bare, 0.95, 0.25, 0)
        bare.tooltip = "Tooltip_SF_Fading"
        pickUp(bare)
        card:setItem(bare)
        check(card.shown == nil, "fading tooltip: and one that was only the line is left with none")
        local plain = Thing("Base.Rock")
        SF.dropFading(lots, plain, 0.7, 0.25, 0, { tip = "Tooltip_Mine" })
        card:setItem(plain)
        check(card.shown == "Tooltip_Mine", "fading tooltip: an item with no tooltip of its own: just the line")
        plain.tooltip = "Enchanted"
        card:setItem(plain)
        check(card.shown == "Enchanted Tooltip_Mine", "fading tooltip: after another mod's line, written since")
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    SandboxVars = savedVars
    if not ok then error(err, 0) end
end
