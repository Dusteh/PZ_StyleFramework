-- Bisection (SF_Bisection.lua): open registry, matching, waist masking, crawler survival, toppling legs debris,
-- NPC guard, and OnWeaponHitCharacter trigger. Loaded by tests/offline.lua.
return function(T)
    local check, SF, Item = T.check, T.SF, T.Item
    require "StyleFramework/SF_Bisection"
    local Bisection = SF._Bisection

    local oldInstanceItem = instanceItem
    local oldZombRandFloat = ZombRandFloat
    local created = {}
    instanceItem = function(fullType) -- luacheck: ignore 111
        local it = {
            fullType = fullType,
            rx = 0, ry = 0, rz = 0,
            getFullType = function(self) return self.fullType end,
            getBodyLocation = function() return "UnderwearBottom" end,
            setWorldXRotation = function(self, v) self.rx = v end,
            setWorldYRotation = function(self, v) self.ry = v end,
            setWorldZRotation = function(self, v) self.rz = v end,
        }
        created[#created + 1] = it
        return it
    end
    ZombRandFloat = function() return 0.1 end -- luacheck: ignore 111

    local function makeZombie(opts)
        opts = opts or {}
        local md = {}
        local worn = {}
        local legsSpawned = {}
        local z = {
            hp = opts.hp or 1.0,
            crawling = opts.crawling == true,
            canWalk = true,
            becomeCrawler = false,
            knockedDown = false,
            avoidDamage = false,
            resetCalled = false,
            worn = worn,
            removedWorn = {},
            legsSpawned = legsSpawned,
        }
        function z:getModData() return md end
        function z:getHealth() return self.hp end
        function z:setHealth(v) self.hp = v end
        function z:isCrawling() return self.crawling end
        function z:toggleCrawling() self.crawling = not self.crawling end
        function z:setCanWalk(v) self.canWalk = v end
        function z:setBecomeCrawler(v) self.becomeCrawler = v end
        function z:knockDown() self.knockedDown = true end
        function z:setAvoidDamage(v) self.avoidDamage = v end
        function z:resetModelNextFrame() self.resetCalled = true end
        function z:getX() return 10.4 end
        function z:getY() return 20.6 end
        function z:getForwardDirection() return { getX = function() return 1 end, getY = function() return 0 end } end
        function z:getWornItems()
            return {
                size = function() return 2 end,
                get = function(_, idx)
                    if idx == 0 then
                        return {
                            getLocation = function() return "base:pants" end,
                            getItem = function() return "pants_item" end,
                        }
                    end
                    return {
                        getLocation = function() return "base:shoes" end,
                        getItem = function() return "shoes_item" end,
                    }
                end,
            }
        end
        function z:removeWornItem(it) self.removedWorn[#self.removedWorn + 1] = it end
        function z:setWornItem(loc, it) worn[loc] = it end
        function z:getCurrentSquare()
            return {
                getX = function() return 10 end,
                getY = function() return 20 end,
                getZ = function() return 0 end,
                AddWorldInventoryItem = function(_, itemType)
                    local leg = instanceItem(itemType)
                    legsSpawned[#legsSpawned + 1] = leg
                    return leg
                end,
            }
        end
        return z
    end

    -- Registration & lookup
    local blade = Item("TestMod.PlasmaBlade", { weapon = true })
    SF.registerBisection{
        id = "test_plasma_bisect",
        items = { "TestMod.PlasmaBlade" },
        chance = 0.5,
        crawlChance = 0.8,
        cauterize = true,
        minDamage = 0.3,
    }
    local found = SF.bisectionFor(nil, nil, blade, 0.8)
    check(found ~= nil and found.id == "test_plasma_bisect" and found.cauterize == true,
        "bisection: registered item matches")
    check(SF.bisectionFor(nil, nil, T.crowbar, 0.8) == nil,
        "bisection: unregistered item does not match")

    -- Direct bisection with crawling upper half + toppling legs
    local z = makeZombie({ hp = 0.9 })
    local res = SF.bisect(z, { cauterize = true, crawl = true })
    check(res.ok and res.crawled and res.cauterized, "bisection: bisect succeeds with crawl+cauterize")
    check(SF.isBisected(z), "bisection: marks zombie as bisected")
    check(#z.removedWorn == 2 and z.removedWorn[1] == "pants_item" and z.removedWorn[2] == "shoes_item",
        "bisection: strips lower clothing including lowercase B42 resource locations (pants + shoes)")
    check(z.worn.UnderwearBottom and z.worn.UnderwearBottom.fullType == Bisection.STUMP_CAUTERIZED,
        "bisection: equips cauterized waist stump")
    check(z.crawling and not z.canWalk and z.becomeCrawler and z.knockedDown and z.hp >= 0.22,
        "bisection: turns upper half into live crawler")
    check(#z.legsSpawned == 1 and z.legsSpawned[1].fullType == Bisection.LEGS_CAUTERIZED,
        "bisection: spawns cauterized severed legs")
    check(z.legsSpawned[1].rx == 0, "bisection: legs start upright")

    -- Topple animation tips legs from 0 -> 90 degrees over delay + duration
    for _ = 1, 20 do Bisection.stepTopple(0.05) end
    check(z.legsSpawned[1].rx >= 89.9 and Bisection.topplingCount() == 0,
        "bisection: topple tips severed legs flat and finishes")

    -- Already-bisected zombie cannot be bisected twice
    local again = SF.bisect(z, { cauterize = true, crawl = false })
    check(not again.ok and again.reason == "already_or_nil", "bisection: refuses already-bisected zombie")

    -- OnWeaponHitCharacter triggers bisection & protects crawler from lethal hit
    local z2 = makeZombie({ hp = 0.5 })
    local oldInstanceof = instanceof
    instanceof = function(obj, cls) return obj == z2 and cls == "IsoZombie" end -- luacheck: ignore 111
    local attacker = T.Player(0)
    Bisection._onWeaponHitCharacter(attacker, z2, blade, 1.2)
    check(SF.isBisected(z2) and z2.crawling and z2.avoidDamage,
        "bisection: lethal hit with registered blade bisects and preserves crawling upper half")
    instanceof = oldInstanceof

    -- Unregister cleanly
    check(SF.unregisterBisection("test_plasma_bisect"), "bisection: unregister returns true")
    check(SF.bisectionFor(nil, nil, blade, 0.8) == nil, "bisection: unregistered entry no longer matches")

    instanceItem = oldInstanceItem -- luacheck: ignore 111
    ZombRandFloat = oldZombRandFloat -- luacheck: ignore 111
end
