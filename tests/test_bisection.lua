-- Bisection (SF_Bisection.lua): open registry, matching, waist masking, crawler survival, masked lower-half corpse
-- with cloned lower-body clothing, NPC guard, and OnWeaponHitCharacter trigger. Loaded by tests/offline.lua.
return function(T)
    local check, SF, Item = T.check, T.SF, T.Item
    require "StyleFramework/SF_Bisection"
    local Bisection = SF._Bisection

    local oldInstanceItem = instanceItem
    local oldZombRandFloat = ZombRandFloat
    local oldIsoZombie = IsoZombie
    local oldIsoDeadBody = IsoDeadBody
    local oldGetCell = getCell

    local created = {}
    instanceItem = function(fullType) -- luacheck: ignore 111
        local copiedVisual = nil
        local loc = "base:pants"
        if fullType == Bisection.STUMP_CAUTERIZED or fullType == Bisection.STUMP_BLOODY
            or fullType == Bisection.STUMP_LOWER_CAUTERIZED or fullType == Bisection.STUMP_LOWER_BLOODY
            or fullType == Bisection.STUMP_NECK_CAUTERIZED or fullType == Bisection.STUMP_NECK_BLOODY
            or fullType == Bisection.STUMP_HEAD_CAUTERIZED or fullType == Bisection.STUMP_HEAD_BLOODY then
            loc = "StyleFramework:BisectMask"
        elseif fullType == Bisection.STUMP_ARM_L_CAUTERIZED or fullType == Bisection.STUMP_ARM_L_BLOODY then
            loc = "StyleFramework:BisectArmL"
        elseif fullType == Bisection.STUMP_ARM_R_CAUTERIZED or fullType == Bisection.STUMP_ARM_R_BLOODY then
            loc = "StyleFramework:BisectArmR"
        elseif fullType == Bisection.STUMP_LEG_L_CAUTERIZED or fullType == Bisection.STUMP_LEG_L_BLOODY then
            loc = "StyleFramework:BisectLegL"
        elseif fullType == Bisection.STUMP_LEG_R_CAUTERIZED or fullType == Bisection.STUMP_LEG_R_BLOODY then
            loc = "StyleFramework:BisectLegR"
        end
        local it = {
            fullType = fullType,
            copiedVisual = nil,
            getFullType = function(self) return self.fullType end,
            getBodyLocation = function() return loc end,
            getVisual = function(self)
                return {
                    copyFrom = function(_, src)
                        copiedVisual = src
                        self.copiedVisual = src
                    end,
                }
            end,
        }
        created[#created + 1] = it
        return it
    end
    ZombRandFloat = function() return 0.1 end -- luacheck: ignore 111

    local spawnedBodies = {}
    getCell = function() return { name = "mock_cell" } end -- luacheck: ignore 111
    IsoZombie = { -- luacheck: ignore 111
        new = function(cell)
            local md = {}
            local bvCleared = false
            local hv = {
                copiedFrom = nil,
                hair = "Long",
                beard = "Full",
                copyFrom = function(self, src) self.copiedFrom = src end,
                setHairModel = function(self, m) self.hair = m end,
                setBeardModel = function(self, m) self.beard = m end,
                getBodyVisuals = function() return { clear = function() bvCleared = true end } end,
            }
            local d = {
                cell = cell,
                worn = {},
                female = false,
                fallOnFront = true,
                hv = hv,
                getModData = function() return md end,
                setCurrent = function(self, sq) self.sq = sq end,
                setCurrentSquare = function(self, sq) self.sq = sq end,
                setX = function(self, v) self.x = v end,
                setY = function(self, v) self.y = v end,
                setZ = function(self, v) self.z = v end,
                setFemale = function(self, v) self.female = v end,
                setFallOnFront = function(self, v) self.fallOnFront = v end,
                setFakeDead = function(self, v) self.fakeDead = v end,
                setForwardDirection = function(self, x, y) self.fx, self.fy = x, y end,
                getHumanVisual = function() return hv end,
                setWornItem = function(self, loc, it) self.worn[tostring(loc):lower()] = it end,
                isBodyVisualsCleared = function() return bvCleared end,
            }
            return d
        end,
    }
    IsoDeadBody = { -- luacheck: ignore 111
        new = function(dummy, wasAlreadyDead)
            local container = {
                cleared = false,
                explored = false,
                clear = function(self) self.cleared = true end,
                setExplored = function(self, v) self.explored = v end,
            }
            local body = {
                dummy = dummy,
                wasAlreadyDead = wasAlreadyDead,
                fakeDead = true,
                reanimateTime = 10.0,
                container = container,
                getContainer = function() return container end,
                setFakeDead = function(self, v) self.fakeDead = v end,
                setReanimateTime = function(self, v) self.reanimateTime = v end,
            }
            spawnedBodies[#spawnedBodies + 1] = body
            return body
        end,
    }

    local function makeVisual(itemType, bodyLoc, tag)
        return {
            tag = tag,
            getItemType = function() return itemType end,
            getScriptItem = function()
                return { getBodyLocation = function() return bodyLoc end }
            end,
        }
    end

    local function makeZombie(opts)
        opts = opts or {}
        local md = {}
        local worn = {}
        local visuals = {
            makeVisual("Base.Shirt_FormalWhite", "base:shirt", "shirt_vis"),
            makeVisual("Base.Trousers_Denim", "base:pants_skinny", "pants_vis"),
            makeVisual("Base.Shoes_BlackBoots", "base:shoes", "shoes_vis"),
        }
        local bodyVisuals = {
            makeVisual("Base.ZedDmg_Foot_R", "base:zed_dmg", "foot_dmg"),
            makeVisual("Base.ZedDmg_FaceSkullLeft", "base:zed_dmg", "head_dmg"),
        }
        local hv = {
            skin = "ZedSkin_02",
            getBodyVisuals = function()
                return {
                    size = function() return #bodyVisuals end,
                    get = function(_, idx) return bodyVisuals[idx + 1] end,
                    remove = function(_, item)
                        for idx = #bodyVisuals, 1, -1 do
                            if bodyVisuals[idx] == item then
                                table.remove(bodyVisuals, idx)
                                return true
                            end
                        end
                        return false
                    end,
                }
            end,
        }
        local z = {
            hp = opts.hp or 1.0,
            crawling = opts.crawling == true,
            female = opts.female == true,
            canWalk = true,
            becomeCrawler = false,
            knockedDown = false,
            avoidDamage = false,
            resetCalled = false,
            worn = worn,
            removedWorn = {},
            hv = hv,
        }
        function z:getModData() return md end
        function z:getHealth() return self.hp end
        function z:setHealth(v) self.hp = v end
        function z:isCrawling() return self.crawling end
        function z:toggleCrawling() self.crawling = not self.crawling end
        function z:isFemale() return self.female end
        function z:setCanWalk(v) self.canWalk = v end
        function z:setBecomeCrawler(v) self.becomeCrawler = v end
        function z:knockDown() self.knockedDown = true end
        function z:setAvoidDamage(v) self.avoidDamage = v end
        function z:resetModelNextFrame() self.resetCalled = true end
        function z:getX() return 10.4 end
        function z:getY() return 20.6 end
        function z:getZ() return 0.0 end
        function z:getForwardDirection() return { getX = function() return 1 end, getY = function() return 0 end } end
        function z:getHumanVisual() return hv end
        function z:getItemVisuals()
            return {
                size = function() return #visuals end,
                get = function(_, idx) return visuals[idx + 1] end,
                remove = function(_, item)
                    for idx = #visuals, 1, -1 do
                        if visuals[idx] == item then
                            table.remove(visuals, idx)
                            return true
                        end
                    end
                    return false
                end,
                add = function(_, iv) visuals[#visuals + 1] = iv end,
            }
        end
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
            return { getX = function() return 10 end, getY = function() return 20 end, getZ = function() return 0 end }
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

    -- Direct bisection with crawling upper half + masked lower-half IsoDeadBody
    local z = makeZombie({ hp = 0.9, female = true })
    local res = SF.bisect(z, { cauterize = true, crawl = true })
    check(res.ok and res.crawled and res.cauterized, "bisection: bisect succeeds with crawl+cauterize")
    check(SF.isBisected(z), "bisection: marks zombie as bisected")
    check(#z.removedWorn == 2 and z.removedWorn[1] == "pants_item" and z.removedWorn[2] == "shoes_item",
        "bisection: strips lower clothing including lowercase B42 resource locations (pants + shoes)")
    check(z:getItemVisuals():size() == 1 and z:getItemVisuals():get(0):getItemType() == "Base.Shirt_FormalWhite",
        "bisection: removes lower ItemVisuals by object reference while keeping upper clothing")
    check(z:getHumanVisual():getBodyVisuals():size() == 1
        and z:getHumanVisual():getBodyVisuals():get(0):getItemType() == "Base.ZedDmg_FaceSkullLeft",
        "bisection: strips leg/foot bodyVisuals while preserving upper-body wound overlays")
    check(z.worn["StyleFramework:BisectMask"]
        and z.worn["StyleFramework:BisectMask"].fullType == Bisection.STUMP_CAUTERIZED,
        "bisection: equips cauterized waist stump on upper half")
    check(z.crawling and not z.canWalk and z.becomeCrawler and z.knockedDown and z.hp >= 0.22,
        "bisection: turns upper half into live crawler")

    -- Lower-half IsoDeadBody verification
    check(#spawnedBodies == 1 and res.legs == spawnedBodies[1],
        "bisection: spawns masked lower-half IsoDeadBody")
    local body = spawnedBodies[1]
    local d = body.dummy
    check(body.wasAlreadyDead == true and body.container.cleared and body.container.explored,
        "bisection: lower corpse skips death side-effects and marks empty container explored")
    check(body.fakeDead == false and body.reanimateTime == -1.0 and d.fakeDead == false,
        "bisection: lower corpse disables fakeDead and reanimation so severed legs never stand up")
    check(d.female == true and d.x == 10.4 and d.y == 20.6 and d.z == 0.0,
        "bisection: lower corpse preserves gender and world position")
    check(d.hv.copiedFrom == z.hv and d.hv.hair == "" and d.hv.beard == "" and d:isBodyVisualsCleared(),
        "bisection: lower corpse copies skin HumanVisual and clears hair/beard/bodyVisuals")
    check(d.worn["base:pants_skinny"] and d.worn["base:pants_skinny"].fullType == "Base.Trousers_Denim"
        and d.worn["base:pants_skinny"].copiedVisual and d.worn["base:pants_skinny"].copiedVisual.tag == "pants_vis",
        "bisection: lower corpse clones zombie pants (including B42 pants_skinny) and ItemVisual")
    check(d.worn["base:shoes"] and d.worn["base:shoes"].fullType == "Base.Shoes_BlackBoots"
        and d.worn["base:shoes"].copiedVisual and d.worn["base:shoes"].copiedVisual.tag == "shoes_vis",
        "bisection: lower corpse clones zombie shoes and ItemVisual")
    check(d.worn["base:shirt"] == nil,
        "bisection: lower corpse excludes upper-body clothing (shirt)")
    check(d.worn["styleframework:bisectmask"]
        and d.worn["styleframework:bisectmask"].fullType == Bisection.STUMP_LOWER_CAUTERIZED,
        "bisection: lower corpse equips cauterized upper-body mask + waist cap")
    check(d:getModData().SFBisectedLower == true,
        "bisection: lower corpse tagged SFBisectedLower")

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

    -- OnDeadBodySpawn re-applies waist stump and invalidates upper-half corpse if WornItems lost it
    local corpseWorn = {}
    local corpseAdded = {}
    local corpseInvalidated = false
    local deadCorpse = {
        getModData = function() return { SFBisected = true, SFBisectedCauterized = true } end,
        getWornItems = function()
            return {
                size = function() return #corpseWorn end,
                get = function(_, idx) return corpseWorn[idx + 1] end,
                setItem = function(_, loc, it)
                    corpseWorn[#corpseWorn + 1] = {
                        getLocation = function() return loc end,
                        getItem = function() return it end,
                    }
                end,
            }
        end,
        getContainer = function()
            return {
                AddItem = function(_, ft)
                    local it = instanceItem(ft)
                    corpseAdded[#corpseAdded + 1] = it
                    return it
                end,
            }
        end,
        invalidateCorpse = function() corpseInvalidated = true end,
    }
    Bisection._onDeadBodySpawn(deadCorpse)
    check(#corpseAdded == 1 and corpseAdded[1].fullType == Bisection.STUMP_CAUTERIZED
        and #corpseWorn == 1 and corpseInvalidated,
        "bisection: OnDeadBodySpawn ensures waist stump is worn on upper-half IsoDeadBody")

    -- Phase 2: sandbox multipliers, moveCuts swing mapping, and optional ZD limb-sever bridge
    local oldSandbox = SandboxVars
    SandboxVars = { StyleFramework = { BisectionChanceMultiplier = 0, BisectionCrawlChance = 100 } } -- luacheck: ignore 111
    check(Bisection.chanceMultiplier() == 0 and Bisection.crawlChance(0.5) == 1.0,
        "bisection: sandbox options override chance multiplier and crawl chance")
    local zBlocked = makeZombie({ hp = 0.5 })
    local oldInst2 = instanceof
    instanceof = function(obj, cls) return obj == zBlocked and cls == "IsoZombie" end -- luacheck: ignore 111
    Bisection._onWeaponHitCharacter(attacker, zBlocked, blade, 1.2)
    check(not SF.isBisected(zBlocked), "bisection: BisectionChanceMultiplier=0 disables bisection")
    SandboxVars.StyleFramework.BisectionChanceMultiplier = 1.0

    -- moveCuts: thrust (cut=none) blocks bisection; cleave/slam resolve prefixed and short move names
    SF.registerBisection{
        id = "test_plasma_bisect",
        items = { "TestMod.PlasmaBlade" },
        chance = 0.5,
        crawlChance = 0.8,
        cauterize = true,
        minDamage = 0.3,
        moveCuts = {
            cleave = { cut = "waist", chanceMult = 2.0 },
            slam = { cut = "head", chanceMult = 1.6 },
            cut1 = { cut = "arm", chanceMult = 1.2 },
            thrust = { cut = "none", chanceMult = 0.0 },
        },
    }
    local curMove = "photonsword:thrust"
    local swingAttacker = {
        getVariableString = function(_, k) return k == "SFMove" and curMove or "" end,
        getVariableBoolean = function() return false end,
    }
    local thrustCut = Bisection.resolveMoveCut(swingAttacker, SF.bisectionFor(swingAttacker, zBlocked, blade, 1.0))
    check(thrustCut.cut == "none" and thrustCut.chanceMult == 0.0,
        "bisection: resolveMoveCut resolves prefixed SFMove (thrust -> none)")
    Bisection._onWeaponHitCharacter(swingAttacker, zBlocked, blade, 1.2)
    check(not SF.isBisected(zBlocked), "bisection: cut=none move (thrust) does not bisect")

    -- Standalone arm & leg severs (100% independent of ZombieDismembermentB42)
    local oldZD = ZombieDismemberment
    ZombieDismemberment = nil -- luacheck: ignore 111

    local zArm = makeZombie({ hp = 0.5 })
    curMove = "photonsword:cut1"
    instanceof = function(obj, cls) return obj == zArm and cls == "IsoZombie" end -- luacheck: ignore 111
    Bisection._onWeaponHitCharacter(swingAttacker, zArm, blade, 1.0)
    check(not SF.isBisected(zArm) and (zArm:getModData().SFArmL == true or zArm:getModData().SFArmR == true)
        and zArm.avoidDamage and zArm.hp >= 0.22,
        "bisection: diagonal swing severs arm standalone with survival roll on lethal hit")
    local secondArm = SF.severLimb(zArm, "arm", { cauterize = true })
    check(secondArm.ok and zArm:getModData().SFArmL == true and zArm:getModData().SFArmR == true
        and zArm.worn["StyleFramework:BisectArmL"] ~= nil and zArm.worn["StyleFramework:BisectArmR"] ~= nil,
        "bisection: second arm sever stacks on dedicated BodyLocation without overwriting first arm")

    local zLeg = makeZombie({ hp = 0.8 })
    local legRes = SF.severLimb(zLeg, "leg", { cauterize = true, survive = true })
    check(legRes.ok and (zLeg:getModData().SFLegL == true or zLeg:getModData().SFLegR == true)
        and zLeg.crawling and not zLeg.canWalk,
        "bisection: single-leg sever works standalone and drops zombie into crawler")

    ZombieDismemberment = { isNPC = function() return false end } -- luacheck: ignore 111

    -- Standalone decapitation via slam + living snapping head spawn & pinning
    local oldAddZombies = addZombiesInOutfit
    local spawnedHeads = {}
    addZombiesInOutfit = function() -- luacheck: ignore 111
        local hz = makeZombie({ hp = 1.0 })
        hz.x, hz.y, hz.z = 0, 0, 0
        hz.useless = false
        hz.setX = function(self, v) self.x = v end
        hz.setY = function(self, v) self.y = v end
        hz.setZ = function(self, v) self.z = v end
        hz.setFemale = function(self, v) self.female = v end
        hz.setUseless = function(self, v) self.useless = v end
        hz.clearWornItems = function(self) self.worn = {} end
        spawnedHeads[#spawnedHeads + 1] = hz
        return { size = function() return 1 end, get = function() return hz end }
    end
    SandboxVars.StyleFramework.LivingHeadChance = 100
    local zHead = makeZombie({ hp = 1.0 })
    local killedBy = nil
    zHead.Kill = function(_, who) killedBy = who end
    curMove = "slam"
    instanceof = function(obj, cls) return obj == zHead and cls == "IsoZombie" end -- luacheck: ignore 111
    Bisection._onWeaponHitCharacter(swingAttacker, zHead, blade, 1.0)
    check(zHead:getModData().SFDecapitated == true and killedBy == swingAttacker
        and zHead.worn["StyleFramework:BisectMask"]
        and zHead.worn["StyleFramework:BisectMask"].fullType == Bisection.STUMP_NECK_CAUTERIZED,
        "bisection: overhead slam decapitates standalone with neck stump and kills body")
    check(#spawnedHeads == 1 and spawnedHeads[1]:getModData().SFLivingHead == true
        and spawnedHeads[1].useless and spawnedHeads[1].hp <= 0.2,
        "bisection: decapitation spawns pinned low-HP living zombie head")
    local h = spawnedHeads[1]
    h.x, h.y = 99, 99
    -- Simulate a wrist watch appearing on the living head + ZD checking isNPC on it
    h:getItemVisuals():add(makeVisual("Base.WristWatch_Left_DigitalBlack", "base:left_wrist", "watch_vis"))
    ZombieDismemberment.isNPC = function() return false end
    Bisection._onZombieUpdate(h)
    check(math.abs(h.x - h:getModData().SFHeadX) < 0.001 and math.abs(h.y - h:getModData().SFHeadY) < 0.001,
        "bisection: onZombieUpdate keeps living head pinned in place")
    check(ZombieDismemberment.isNPC(h) == true,
        "bisection: ZD head guard prevents ZombieDismemberment from severing extra limbs off living head")
    local hasWatch = false
    for idx = 0, h:getItemVisuals():size() - 1 do
        if h:getItemVisuals():get(idx):getItemType() == "Base.WristWatch_Left_DigitalBlack" then hasWatch = true end
    end
    check(not hasWatch, "bisection: living head strips wrist/hand clothing on update")
    addZombiesInOutfit = oldAddZombies -- luacheck: ignore 111

    -- Phase 3 NPC support: lethal-only bisection (no crawling), respects BisectionOnNpcs
    local oldIsNpc = SF.isNpc
    local zNpc = makeZombie({ hp = 1.0 })
    SF.isNpc = function(ch) return ch == zNpc end
    curMove = "cleave"
    instanceof = function(obj, cls) return obj == zNpc and cls == "IsoZombie" end -- luacheck: ignore 111
    SandboxVars.StyleFramework.BisectionOnNpcs = true
    Bisection._onWeaponHitCharacter(swingAttacker, zNpc, blade, 0.5)
    check(not SF.isBisected(zNpc), "bisection: non-lethal hit on NPC does not bisect")
    Bisection._onWeaponHitCharacter(swingAttacker, zNpc, blade, 1.5)
    check(SF.isBisected(zNpc) and not zNpc.crawling,
        "bisection: lethal hit on NPC bisects cleanly without turning NPC into crawler")
    local zNpcOff = makeZombie({ hp = 0.5 })
    SF.isNpc = function(ch) return ch == zNpcOff end
    SandboxVars.StyleFramework.BisectionOnNpcs = false
    instanceof = function(obj, cls) return obj == zNpcOff and cls == "IsoZombie" end -- luacheck: ignore 111
    Bisection._onWeaponHitCharacter(swingAttacker, zNpcOff, blade, 1.5)
    check(not SF.isBisected(zNpcOff), "bisection: BisectionOnNpcs=false blocks NPC bisection")
    SF.isNpc = oldIsNpc

    ZombieDismemberment = oldZD -- luacheck: ignore 111
    SandboxVars = oldSandbox -- luacheck: ignore 111
    instanceof = oldInst2

    -- Unregister cleanly
    check(SF.unregisterBisection("test_plasma_bisect"), "bisection: unregister returns true")
    check(SF.bisectionFor(nil, nil, blade, 0.8) == nil, "bisection: unregistered entry no longer matches")

    instanceItem = oldInstanceItem -- luacheck: ignore 111
    ZombRandFloat = oldZombRandFloat -- luacheck: ignore 111
    IsoZombie = oldIsoZombie -- luacheck: ignore 111
    IsoDeadBody = oldIsoDeadBody -- luacheck: ignore 111
    getCell = oldGetCell -- luacheck: ignore 111
end
