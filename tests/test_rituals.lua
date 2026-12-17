-- Rituals (SF_Rituals.lua): sites found by tag and by tile, a buildable's OnCreate, the checks (site, knowledge,
-- cooldown, offerings, available) and their reasons, a single-player perform through the effect (offerings taken,
-- kept ones and equipped items left, the site removed, the boon granted and counted in SF.getAbilityStat, the
-- cooldown set), a perform that refuses consuming nothing, the sandbox's multipliers and lasting sites, boons
-- running out each minute with onApply / onTick / onRemove, the client's copy from the server (R.receive), the
-- server's answer (R.serverPerform) and its "rituals" message, and zones (added, ticked while loaded, ended).
-- Loaded by tests/offline.lua (T: check, Player, Item). Every global it sets is put back.
return function(T)
    local check = T.check
    local names = { "getCell", "getGameTime", "isClient", "isServer", "SandboxVars", "sendServerCommand",
        "sendRemoveItemFromContainer", "getSpecificPlayer", "getNumActivePlayers", "HaloTextHelper", "ModData",
        "ArrayList", "WorldMapVisited", "WorldMapVisitedServer", "Perks", "addXp" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end

    local ok, err = pcall(function()
        local SF = require "StyleFramework/SF_Rituals"
        local R = SF._Rituals
        local hours = 100
        getGameTime = function() return { getWorldAgeHours = function() return hours end } end
        isClient = function() return false end
        isServer = function() return false end
        SandboxVars = { StyleFramework = {} }
        ModData = nil
        R.resetZones()
        local halo = {}
        HaloTextHelper = {
            addGoodText = function(_, s) halo[#halo + 1] = "good:" .. s end,
            addBadText = function(_, s) halo[#halo + 1] = "bad:" .. s end,
        }

        local function list(t)
            return { size = function() return #t end, get = function(_, i) return t[i + 1] end }
        end
        -- The world: squares by "x,y,z", each with its objects.
        local squares = {}
        local function Square(x, y, z)
            local sq = { x = x, y = y, z = z, objects = {} }
            function sq:getX() return self.x end
            function sq:getY() return self.y end
            function sq:getZ() return self.z end
            function sq:getObjects() return list(self.objects) end
            function sq:transmitRemoveItemFromSquare(obj)
                for i, o in ipairs(self.objects) do
                    if o == obj then table.remove(self.objects, i) obj.square = nil return end
                end
            end
            squares[x .. "," .. y .. "," .. z] = sq
            return sq
        end
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z) return squares[x .. "," .. y .. "," .. z] end,
                getZombieList = function() return list({}) end,
            }
        end
        local function Thing(square, sprite)
            local o = { square = square, modData = {}, blocks = true }
            function o:getSprite() return { getName = function() return sprite end } end
            function o:getSquare() return self.square end
            function o:getModData() return self.modData end
            function o:setBlockAllTheSquare(on) self.blocks = on end
            square.objects[#square.objects + 1] = o
            return o
        end

        -- The performer, at 10.5, 10.5, 0, with an inventory and a bag.
        local p = T.Player(0)
        p.x, p.y, p.z = 10.5, 10.5, 0
        function p:getX() return self.x end
        function p:getY() return self.y end
        function p:getZ() return self.z end
        function p:getOnlineID() return 7 end
        function p:isLocalPlayer() return true end
        local function Container(items)
            local c = { items = items }
            function c:getItems() return list(self.items) end
            function c:DoRemoveItem(item)
                for i, it in ipairs(self.items) do if it == item then table.remove(self.items, i) return end end
            end
            for _, it in ipairs(items) do it.container = c end
            return c
        end
        local function give(item, container)
            container.items[#container.items + 1] = item
            item.container = container
            function item:getContainer() return self.container end
            return item
        end
        local inv = Container({})
        p.getInventory = function() return inv end
        local bagInv = Container({})
        local bag = T.Item("Base.Bag_Schoolbag")
        bag.bagItems = true
        function bag:getInventory() return bagInv end
        give(bag, inv)
        local function candle(container) return give(T.Item("Base.Candle"), container or inv) end
        candle(); candle(bagInv)
        local knife = give(T.Item("Base.KitchenKnife", { tags = { "test:tag" } }), inv)
        local equippedCandle = candle()
        p:hold(equippedCandle, nil)

        local circleSquare = Square(11, 10, 0)
        local farSquare = Square(30, 30, 0)
        local applied, ticked, removedBoons = {}, 0, {}

        -- Registration and its errors.
        check(not pcall(SF.registerRitualSite, "", {}), "rituals: a site needs an id")
        check(not pcall(SF.registerRitual, "test_nosite", {}), "rituals: a ritual needs sites")
        SF.registerRitualSite("test_circle", { name = "Test Circle", spritePrefix = "test_circle_01_" })
        SF.registerRitualSite("test_shrine", { name = "Test Shrine", sprites = { "test_shrine_0" }, consumed = false })
        SF.registerBoon("test_focus", {
            name = "Focus", stats = { cost = -25, power = 10 },
            onApply = function(_, boon) applied[#applied + 1] = boon.id end,
            onTick = function() ticked = ticked + 1 end,
            onRemove = function(_, boon) removedBoons[#removedBoons + 1] = boon.id end,
        })
        SF.registerBoon("test_narrow", { stats = { power = 5 }, abilities = { "test_spark" } })
        local known = true
        SF.registerRitual("test_attune", {
            sites = "test_circle", name = "Attune", castSeconds = 4, cooldownHours = 24,
            known = function() return known end,
            offerings = { { type = "Base.Candle", count = 2 }, { tag = "test:tag", keep = true } },
            boons = { { id = "test_focus", hours = 6 }, { id = "test_narrow", hours = 6, power = 2 } },
        })
        local performed = 0
        local refuse = false
        local shown = {}
        SF.registerRitual("test_banish", {
            sites = { "test_circle", "test_shrine" }, name = "Banish",
            perform = function(_, ctx)
                if refuse then return false, "UI_Test_TooBright" end
                performed = performed + 1
                ctx.data.killed = 3
                ctx.data.ok = "mine" -- reserved: never copied over the framework's
                SF.addRitualZone{ kind = "sf_sanctuary", x = ctx.x, y = ctx.y, z = ctx.z, radius = 8,
                    hours = 2 }
            end,
            show = function(_, ctx) shown[#shown + 1] = ctx.data.killed end,
        })
        check(SF.getRitual("test_banish").kind == "world" and SF.getRitual("test_attune").kind == "boon",
            "rituals: a ritual with perform is a world ritual, one without a boon ritual")

        -- Sites: by tile, by tag, OnCreate.
        local circle = Thing(circleSquare, "test_circle_01_3")
        check(SF.getRitualSiteForObject(circle).id == "test_circle", "rituals: a site is found by its tile prefix")
        local tagged = Thing(farSquare, "something_else_0")
        check(SF.getRitualSiteForObject(tagged) == nil, "rituals: an untagged object of another tile is no site")
        SF.ritualSiteOnCreate("test_shrine")({ thumpable = tagged })
        check(SF.getRitualSiteForObject(tagged).id == "test_shrine" and tagged.blocks == false,
            "rituals: OnCreate tags the built object and leaves its square walkable")
        local obj, site = SF.findNearbyRitualSite(p)
        check(obj == circle and site.id == "test_circle", "rituals: the nearby site is found")
        check(#SF.ritualsForSite("test_circle", p) == 2 and #SF.ritualsForSite("test_shrine", p) == 1,
            "rituals: each site lists the rituals it takes")
        known = false
        check(#SF.ritualsForSite("test_circle", p) == 1, "rituals: a site lists only known rituals to a character")

        -- Checks.
        local okNow, reason = SF.canPerformRitual(p, "test_attune", circle)
        check(not okNow and reason == "UI_SF_Ritual_NotKnown", "rituals: an unknown ritual is refused")
        known = true
        okNow, reason = SF.canPerformRitual(p, "test_attune", tagged)
        check(not okNow and reason == "UI_SF_Ritual_WrongSite", "rituals: a ritual at a site that doesn't take it")
        local status = SF.ritualOfferingsStatus(p, "test_attune")
        check(status[1].have == 2 and status[1].need == 2 and status[2].have == 1 and status[2].keep,
            "rituals: offerings counted in bags too, never what's held: " .. status[1].have)

        -- Perform (single player: the effect runs both sides here).
        check(SF.performRitual(p, "test_attune", circle) == true, "rituals: the boon ritual is performed")
        check(#inv.items == 3 and #bagInv.items == 0, "rituals: the two candles taken, from the inventory and bag")
        check(knife.container == inv and inv.items[3] == equippedCandle or inv.items[2] == equippedCandle,
            "rituals: the kept offering and the held candle stay")
        check(#circleSquare.objects == 0, "rituals: the circle is used up")
        check(SF.hasBoon(p, "test_focus") and math.abs(SF.boonHoursLeft(p, "test_focus") - 6) < 1e-6,
            "rituals: the boon lasts its hours")
        check(applied[1] == "test_focus", "rituals: the boon's onApply ran")
        check(SF.getAbilityStat(p, "anything", "cost") == -25, "rituals: a boon counts in SF.getAbilityStat")
        check(SF.getAbilityStat(p, "test_spark", "power") == 20 and SF.getAbilityStat(p, "other", "power") == 10,
            "rituals: a narrowed boon only for its abilities, times its power")
        check(SF._Progression.share(p, "anything", "cost") == 0.75, "rituals: the framework's cost share feels it")
        check(SF.ritualCooldownLeft(p, "test_attune") == 24, "rituals: the cooldown is set")
        check(halo[#halo] == "good:UI_SF_Ritual_Done Attune", "rituals: the performer hears it's done")

        -- The cooldown refuses; a second grant refreshes without a second onApply.
        local circle2 = Thing(circleSquare, "test_circle_01_0")
        candle(); candle()
        okNow, reason = SF.canPerformRitual(p, "test_attune", circle2)
        check(not okNow and reason == "UI_SF_Ritual_Cooldown", "rituals: the cooldown refuses")
        SF.grantBoon(p, "test_focus", 1)
        check(#applied == 1 and math.abs(SF.boonHoursLeft(p, "test_focus") - 6) < 1e-6,
            "rituals: a shorter grant keeps the later end, applied once")

        -- Missing offerings: the reason names the one short.
        SandboxVars.StyleFramework.RitualCooldownMultiplier = 0
        R.record(p).cd = {}
        inv.items = { bag, knife, equippedCandle }
        okNow, reason = SF.canPerformRitual(p, "test_attune", circle2)
        check(not okNow and reason == "UI_SF_Ritual_Missing", "rituals: missing offerings refuse")
        halo = {}
        SF.performRitual(p, "test_attune", circle2)
        check(halo[1] == "bad:UI_SF_Ritual_Missing Candle" and #circleSquare.objects == 1,
            "rituals: a refusal says what's missing and takes nothing: " .. tostring(halo[1]))

        -- A world ritual that refuses consumes nothing; then performed, at a lasting site.
        refuse = true
        local shrine = tagged
        p.x, p.y = 30.5, 31.5
        check(SF.performRitual(p, "test_banish", shrine) == true and performed == 0 and #farSquare.objects == 1,
            "rituals: a perform that refuses runs nothing")
        check(halo[#halo] == "bad:T:UI_Test_TooBright", "rituals: its reason is told: " .. tostring(halo[#halo]))
        refuse = false
        SF.performRitual(p, "test_banish", shrine)
        check(performed == 1 and shown[1] == 3, "rituals: the world ritual ran, and show got its data")
        check(#farSquare.objects == 1, "rituals: a site that isn't consumed stays")
        check(SF.ritualCooldownLeft(p, "test_banish") == 0, "rituals: no cooldown, none set")

        -- Zones.
        local zones = SF.getRitualZones()
        check(#zones == 1 and zones[1].kind == "sf_sanctuary" and zones[1].radius == 8,
            "rituals: the world ritual left a zone")
        check(#SF.ritualZonesAt(32, 32, 0) == 1 and #SF.ritualZonesAt(50, 50, 0) == 0
            and #SF.ritualZonesAt(32, 32, 1) == 0, "rituals: zonesAt finds it inside, on its floor only")
        local zoneTicks = 0
        SF.registerRitualZoneKind("test_kind", { tick = function() zoneTicks = zoneTicks + 1 end })
        SF.addRitualZone{ kind = "test_kind", x = 30, y = 30, z = 0, radius = 5, hours = 1 }
        SF.addRitualZone{ kind = "test_kind", x = 500, y = 500, z = 0, radius = 5, hours = 1 }
        check(SF.addRitualZone{ kind = "nope", x = 1, y = 1, radius = 1, hours = 1 } == nil,
            "rituals: a zone of an unknown kind isn't added")
        R.tickZones(true)
        check(zoneTicks == 1, "rituals: a zone ticks only while its square is loaded")
        hours = hours + 1.5
        R.tickZones(true)
        check(#SF.getRitualZones() == 1, "rituals: zones end on time (the 2-hour one stays)")

        -- Boons run out each minute: onTick, then onRemove.
        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function(i) return i == 0 and p or nil end
        T.fire("EveryOneMinute")
        check(ticked >= 1, "rituals: a live boon ticks each minute")
        hours = hours + 6
        T.fire("EveryOneMinute")
        check(not SF.hasBoon(p, "test_focus") and removedBoons[1] == "test_focus",
            "rituals: the boon runs out and onRemove runs")
        check(SF.getAbilityStat(p, "anything", "cost") == 0, "rituals: and no longer counts")

        -- The sandbox: boon duration 0 grants nothing; sites kept when RitualsConsumeSites is off.
        SandboxVars.StyleFramework.RitualBoonDurationMultiplier = 0
        check(SF.grantBoon(p, "test_focus", 5) == nil, "rituals: boon duration 0 grants nothing")
        SandboxVars.StyleFramework.RitualBoonDurationMultiplier = 2
        SandboxVars.StyleFramework.RitualsConsumeSites = false
        candle(); candle()
        p.x, p.y = 10.5, 10.5
        SF.performRitual(p, "test_attune", circle2)
        check(#circleSquare.objects == 1, "rituals: with RitualsConsumeSites off, the site stays")
        check(math.abs(SF.boonHoursLeft(p, "test_focus") - 12) < 1e-6, "rituals: duration multiplier doubles it")

        -- The client's copy from the server: new boons applied, gone ones removed.
        applied, removedBoons = {}, {}
        local q = T.Player(1)
        q.modData[R.CHARACTER_KEY] = { cd = {}, boons = { test_narrow = { untilH = hours + 1 } } }
        R.receive(q, { cd = { test_attune = hours + 3 }, boons = { test_focus = { untilH = hours + 2, power = 1 } } })
        check(SF.hasBoon(q, "test_focus") and not SF.hasBoon(q, "test_narrow") and applied[1] == "test_focus",
            "rituals: the client's copy applies what's new and drops what's gone")
        check(math.abs(SF.ritualCooldownLeft(q, "test_attune") - 3) < 1e-6, "rituals: and takes the cooldowns")

        -- The server: answers in data, and tells the player's client.
        isServer = function() return true end
        local sent = {}
        sendServerCommand = function(_, module, command, args)
            sent[#sent + 1] = { module = module, command = command, args = args }
        end
        sendRemoveItemFromContainer = function() sent[#sent + 1] = { removed = true } end
        local data = { ritual = "test_attune", x = 11, y = 10, z = 0 }
        candle(); candle()
        check(R.serverPerform(p, data) == true and data.ok == true and data.site == "test_circle",
            "rituals: the server performs it and says so in data")
        check(data.boon == "test_focus" and data.hours > 0, "rituals: with the boon it granted")
        local removedSent, ritualsSent = 0, nil
        for _, s in ipairs(sent) do
            if s.removed then removedSent = removedSent + 1 end
            if s.command == "rituals" then ritualsSent = s.args end
        end
        check(removedSent == 2 and ritualsSent and ritualsSent.player == 7 and ritualsSent.boons.test_focus,
            "rituals: the offerings' removal and the player's record are sent")
        data = { ritual = "test_attune", x = 40, y = 40, z = 0 }
        check(R.serverPerform(p, data) == true and data.ok == false and data.reason == "UI_SF_Ritual_WrongSite",
            "rituals: a request at a square with no site is answered with its reason")
        check(R.serverPerform(p, { ritual = "nope", x = 1, y = 1 }) == false,
            "rituals: a malformed request is dropped")
        data = { ritual = "test_banish", x = 30, y = 30, z = 0 }
        refuse = false
        p.x, p.y = 30.5, 31.5
        R.serverPerform(p, data)
        check(data.ok == true and data.killed == 3, "rituals: perform's own data goes out, reserved keys untouched")
        isServer = function() return false end
        SandboxVars.StyleFramework = {}

        -- A multi-tile site (a 2x2 stand-in for the 5x5 circle): the game's sprite grid links its tiles.
        ArrayList = { new = function()
            local t = {}
            return { add = function(_, v) t[#t + 1] = v end, size = function() return #t end,
                get = function(_, i) return t[i + 1] end }
        end }
        SF.registerRitualSite("test_big", { name = "Big Circle", spritePrefix = "test_big_", tiles = 4,
            standInside = true })
        local middleSeen
        SF.registerRitual("test_big_rite", { sites = "test_big", name = "Big Rite",
            show = function(_, ctx) middleSeen = { ctx.x, ctx.y } end })
        local grid = {}
        for i, at in ipairs({ { 50, 50 }, { 51, 50 }, { 50, 51 }, { 51, 51 } }) do
            local part = Thing(Square(at[1], at[2], 0), "test_big_" .. (i - 1))
            function part:hasSpriteGrid() return true end
            function part:getSpriteGridObjectsIncludingSelf(out)
                for _, g in ipairs(grid) do
                    if g.square then out:add(g) end
                end
                return out
            end
            grid[i] = part
        end
        check(#SF.ritualSiteParts(grid[4]) == 4, "rituals: a multi-tile site's parts are its sprite grid")
        local mx, my = SF.ritualSiteMiddle(grid[1])
        check(mx == 51 and my == 51, "rituals: its middle is the centre of its tiles")
        p.x, p.y = 51, 51
        check(SF.canPerformRitual(p, "test_big_rite", grid[3]) == true, "rituals: usable from any of its tiles")
        local cornerSquare = grid[2].square
        cornerSquare:transmitRemoveItemFromSquare(grid[2])
        okNow, reason = SF.canPerformRitual(p, "test_big_rite", grid[1])
        check(not okNow and reason == "UI_SF_Ritual_Incomplete", "rituals: a site missing a tile is refused")
        grid[2].square = cornerSquare
        cornerSquare.objects[#cornerSquare.objects + 1] = grid[2]
        SF.performRitual(p, "test_big_rite", grid[1])
        local left = 0
        for _, g in ipairs(grid) do if g.square then left = left + 1 end end
        check(left == 0, "rituals: the whole site is used up, every tile")
        check(middleSeen and middleSeen[1] == 51 and middleSeen[2] == 51, "rituals: show gets the site's middle")

        -- Rare rites at a shrine: found by the shrine's tiles, left to its window, never used up.
        SF.registerShrine("test_altar", { name = "Test Altar", sprites = { "test_altar_0" }, actions = {} })
        SF.registerRitualSite("test_altar_rites", { shrine = "test_altar", consumed = true })
        SF.registerRitual("test_rare", { sites = "test_altar_rites", name = "Rare" })
        check(SF.getRitualSite("test_altar_rites").consumed == false, "rituals: a shrine's site is never used up")
        local altarSquare = Square(60, 60, 0)
        local altar = Thing(altarSquare, "test_altar_0")
        check(SF.getRitualSiteForObject(altar).id == "test_altar_rites", "rituals: a shrine's object is its site")
        check(SF.ritualSitesForShrine("test_altar")[1].id == "test_altar_rites", "rituals: the shrine lists it")
        p.x, p.y = 61, 60.5
        check(SF.findNearbyRitualSite(p) == nil and SF.findNearbyRitualSite(p, nil, true) == altar,
            "rituals: found nearby only when asked (the shrine's window has it)")
        SF.performRitual(p, "test_rare", altar)
        check(#altarSquare.objects == 1, "rituals: the altar stays after a rare rite")

        -- The map around a spot, as a read map teaches it: the single player's map, or the server's for that player.
        local known
        WorldMapVisited = { getInstance = function() return { setKnownInSquares = function(_, ...)
            known = { "local", ... } end } end }
        WorldMapVisitedServer = { getInstance = function() return { setKnownInSquares = function(_, who, ...)
            known = { who, ... } end } end }
        check(SF.revealMapAround(p, 100.5, 200.5, 50) and known[1] == "local" and known[2] == 50 and known[3] == 150
            and known[4] == 150 and known[5] == 250, "rituals: the map around a spot is learned in single player")
        isServer = function() return true end
        check(SF.revealMapAround(p, 100, 200, 10) and known[1] == p, "rituals: and on a server, for that player")
        isServer = function() return false end
        check(not SF.revealMapAround(p, 100, 200, 0), "rituals: a radius of 0 learns nothing")
        isClient = function() return true end
        known = nil
        check(not SF.revealMapAround(p, 100, 200, 10) and known == nil, "rituals: a multiplayer client asks nothing")
        isClient = function() return false end

        -- A boon's "xp:<mastery>" stat scales that mastery's XP.
        require "StyleFramework/SF_Mastery"
        Perks = { TestRiteSkill = "TestRiteSkill" }
        local given = {}
        addXp = function(_, _, amount) given[#given + 1] = amount end
        SF.registerMastery{ id = "test_rite_mastery", perk = "TestRiteSkill", points = {}, xp = 10 }
        SF.registerBoon("test_rite_focus", { stats = { ["xp:test_rite_mastery"] = 100 } })
        p.isPlayer = true
        SF.awardMastery(p, "test_rite_mastery", 1)
        SF.grantBoon(p, "test_rite_focus", 1)
        SF.awardMastery(p, "test_rite_mastery", 1)
        SF.clearBoon(p, "test_rite_focus")
        check(given[1] == 10 and given[2] == 20, "rituals: a focus boon doubles a mastery's XP (" .. tostring(given[1])
            .. ", " .. tostring(given[2]) .. ")")
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    check(ok, "rituals: ran without error: " .. tostring(err))
end
