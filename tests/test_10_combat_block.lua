-- Moved from tests/offline.lua: Block abilities (SF_Block.lua): the guard's, never in a slot or the window; the pick,
-- the fallback, the hit guard, the framework's own block, raising and lowering, and the relay.
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, Player = Player, Item = Item, ... }.
-- Numbered so it runs before test_11_sneak.lua, keeping the original inline execution order.
-- Stubs instanceof, isClient, isServer, ZombRand, sendServerCommand, print and SandboxVars; all put back at the end.

local function Facing(p, x, y, fx, fy)
    p.x, p.y, p.fx, p.fy = x, y, fx, fy
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getForwardDirection()
        local me = self
        return { getX = function() return me.fx end, getY = function() return me.fy end }
    end
    function p:isOnFloor() return self.floor == true end
    function p:getOnlineID() return self.onlineId or 7 end
    function p:isRecipeKnown(name) return self.recipes and self.recipes[name] == true end
    function p:getPerkLevel(perk) return self.levels and self.levels[perk] or 0 end
    function p:getEmitter() return { playSound = function() end } end
    return p
end

-- Saves the globals the section stubs, stubs them, and builds the shared context (c.roll drives ZombRand).
local function setUp(T)
    local was = { instanceof = instanceof, isClient = isClient, isServer = isServer, ZombRand = ZombRand,
        sendServerCommand = sendServerCommand, print = print, SandboxVars = SandboxVars }
    local c = { check = T.check, SF = T.SF, Item = T.Item, was = was, lines = {}, roll = 0 }
    local lines = c.lines
    print = function(line)
        lines[#lines + 1] = tostring(line)
    end
    instanceof = function(o, kind)
        if type(o) == "table" and kind == "IsoZombie" then return o.isZombie == true end
        return was.instanceof(o, kind)
    end
    isClient, isServer = function() return false end, function() return false end
    ZombRand = function() return c.roll end
    SandboxVars = { StyleFramework = { BlockChanceMin = 20, BlockChanceMax = 70, BlockEndurance = 3 } }
    require "StyleFramework/SF_Block"
    c.Block = c.SF._Block
    c.Relay = require "StyleFramework/SF_Relay"
    c.p = Facing(T.Player(3), 10, 10, 1, 0)
    c.blockKatana = T.Item("Base.Katana", { weapon = true })
    c.blockCrowbar = T.Item("Base.Crowbar", { weapon = true })
    c.blockPistol = T.Item("Base.Pistol", { weapon = true, ranged = true })
    c.SF.setItemSkills("Base.Crowbar", { "Blunt" })
    return c
end

local function tearDown(was)
    instanceof, isClient, isServer, ZombRand, sendServerCommand, print, SandboxVars = was.instanceof, was.isClient,
        was.isServer, was.ZombRand, was.sendServerCommand, was.print, was.SandboxVars
end

-- The framework's own block is a block ability: out of the slots, the window and the groups.
local function frameworkBlockListing(c)
    local check, SF, p = c.check, c.SF, c.p
    check(SF.isBlockAbility("sf_block") and SF.getAbility("sf_block")["class"] == "block",
        "block: sf_block is a block ability")
    local listed = false
    for _, a in ipairs(SF.getAbilities()) do if a.id == "sf_block" then listed = true end end
    local blocks = {}
    for _, a in ipairs(SF.getBlockAbilities()) do
        blocks[#blocks + 1] = a.id
    end
    check(not listed and blocks[1] == "sf_block", "block: not among the slot abilities, listed with the block ones")
    local guardGroup = false
    for _, g in ipairs(SF.getAbilityGroups()) do if g == "UI_SF_Abilities_Guard" then guardGroup = true end end
    check(not guardGroup, "block: its group isn't one of the window's")
    check(not SF.setAbilitySlot(p, 1, "sf_block"), "block: can't go in a slot")
    local ok, why = SF.useAbility(p, "sf_block")
    check(not ok and why == "UI_SF_Ability_GuardOnly", "block: SF.useAbility refuses it (" .. tostring(why) .. ")")
    -- ["class"] rather than class =: lizard's Lua reader treats a bare `class` as a keyword and loses the scope.
    check(not pcall(SF.registerAbility, { id = "sft_odd", ["class"] = "stance", known = function() return true end }),
        "block: an unknown class is refused")
end

-- Two of a mod's own: a parry for the katana (auto), and a shield picked by hand (no auto).
local function registerModBlocks(c)
    local seen = { parryHits = 0, raisedWith = nil, lowered = 0 }
    c.SF.registerAbility({ id = "sft_parry", ["class"] = "block", learn = "SFT_Parry", auto = 5,
        fits = function(_, item) return item ~= nil and item:getFullType() == "Base.Katana" end,
        block = function() seen.parryHits = seen.parryHits + 1 return true end })
    c.SF.registerAbility({ id = "sft_shield", ["class"] = "block", known = function() return true end,
        block = function() return 0.5 end,
        raise = function(_, a) seen.raisedWith = a.id end, lower = function() seen.lowered = seen.lowered + 1 end })
    return seen
end

local function guardPicks(c)
    local check, SF, p = c.check, c.SF, c.p
    local blockKatana, blockCrowbar, blockPistol = c.blockKatana, c.blockCrowbar, c.blockPistol
    p:hold(blockKatana, nil)
    check(SF.guardAbilityFor(p, blockKatana).id == "sf_block",
        "block: a parry not learned isn't used; the framework's is")
    p.recipes = { SFT_Parry = true }
    check(SF.guardAbilityFor(p, blockKatana).id == "sft_parry",
        "block: with no pick, the highest auto that fits the item")
    check(SF.guardAbilityFor(p, blockCrowbar).id == "sf_block", "block: another melee weapon gets the framework's")
    check(SF.guardAbilityFor(p, nil) == nil and SF.guardAbilityFor(p, blockPistol) == nil,
        "block: empty hands or a gun: no block without a pick (the shield has no auto)")
    check(not SF.setGuardAbility(p, "sft_zap") and not SF.setGuardAbility(p, "nope"),
        "block: a slot ability or an unknown id can't be the guard's")
    check(SF.setGuardAbility(p, "sft_shield") and SF.getGuardAbilityId(p) == "sft_shield"
        and p.modData.SFAbilities.guard == "sft_shield", "block: the pick is kept in modData")
    check(SF.guardAbilityFor(p, blockKatana).id == "sft_shield" and SF.guardAbilityFor(p, nil).id == "sft_shield",
        "block: the pick wins wherever it fits")
    p.recipes = {}
    check(not SF.setGuardAbility(p, "sft_parry"), "block: a block ability not known can't be picked")
    p.recipes = { SFT_Parry = true }
    check(SF.setGuardAbility(p, "sft_parry") and SF.guardAbilityFor(p, blockCrowbar).id == "sf_block",
        "block: a pick that doesn't fit the item falls back")
    check(SF.setGuardAbility(p, nil) and SF.getGuardAbilityId(p) == nil, "block: the pick clears")
end

-- Raising and lowering run the active ability's hooks.
local function raiseAndLower(c, seen)
    local check, SF, p = c.check, c.SF, c.p
    SF.setGuardAbility(p, "sft_shield")
    SF.setGuarding(p, true)
    check(seen.raisedWith == "sft_shield", "block: raising the guard runs the ability's raise")
    SF.setGuarding(p, false)
    check(seen.lowered == 1, "block: lowering it runs its lower")
end

-- The hit guard asks the active ability, only while the guard is up.
local function hitGuard(c, seen)
    local check, SF, p, Block = c.check, c.SF, c.p, c.Block
    local zombie = Facing({ isZombie = true, modData = {} }, 11, 10, -1, 0)
    function zombie:setStaggerBack(on) self.staggered = on end
    local hit = { attacker = zombie, target = p, weapon = c.blockCrowbar, authority = true }
    check(Block.guardHit(hit) == nil, "block: guard down, no say")
    SF.setGuarding(p, true)
    check(Block.guardHit(hit) == 0.5, "block: guard up, the picked ability answers (the shield soaks half)")
    SF.setGuardAbility(p, "sft_parry")
    check(Block.guardHit(hit) == true and seen.parryHits == 1, "block: ... and the parry stops it")
    return zombie, hit
end

local function loggedBlock(lines)
    local blockLogged = false
    for _, line in ipairs(lines) do
        if line:find("[StyleFramework] block ability=sf_block", 1, true) then blockLogged = true end
    end
    return blockLogged
end

-- The framework's block: a melee blow from in front, by chance and skill, for endurance.
local function frameworkBlockChance(c, zombie, hit)
    local check, SF, p, Block = c.check, c.SF, c.p, c.Block
    SF.setGuardAbility(p, nil)
    p:hold(c.blockCrowbar, nil)
    p.stats.ENDURANCE = 1
    c.roll = 19
    check(Block.guardHit(hit) == true and math.abs(p.stats.ENDURANCE - 0.97) < 1e-9 and zombie.staggered,
        "block: blocked at the unskilled 20%, 3% endurance, the zombie staggered")
    check(loggedBlock(c.lines), "block: logs block")
    c.roll = 20
    check(Block.guardHit(hit) == nil, "block: a roll over the chance isn't blocked")
    p.levels = { Blunt = 10 }
    c.roll = 69
    check(Block.guardHit(hit) == true, "block: at level 10, up to the skilled 70%")
    c.roll = 0
end

local function frameworkBlockRefusals(c, zombie, hit)
    local check, p, Block = c.check, c.p, c.Block
    zombie.x = 9
    check(Block.guardHit(hit) == nil, "block: a blow from behind isn't blocked")
    zombie.x = 11
    local shot = { attacker = zombie, target = p, weapon = c.blockPistol, ranged = true, authority = true }
    check(Block.guardHit(shot) == nil,
        "block: a shot isn't the framework block's")
    check(Block.guardHit({ attacker = zombie, target = p, authority = true }) == nil, "block: nor bare hands")
    p.stats.ENDURANCE = 0.01
    check(Block.guardHit(hit) == nil and p.stats.ENDURANCE == 0.01, "block: too tired, no block, nothing spent")
    p.stats.ENDURANCE = 1
    p.floor = true
    check(Block.guardHit(hit) == nil, "block: on the floor, no block")
    p.floor = false
    p:hold(nil, nil)
    check(Block.guardHit(hit) == nil, "block: empty hands, no block")
    p:hold(c.blockCrowbar, nil)
end

-- On the server, the client is told to take the endurance (it's kept there).
local function serverBlockCost(c, hit)
    local p = c.p
    local sent = {}
    isServer = function() return true end
    sendServerCommand = function(player, module, command, args)
        sent[#sent + 1] = { module = module, command = command, args = args }
    end
    c.check(c.Block.guardHit(hit) == true and sent[1] and sent[1].command == "blockCost"
        and sent[1].args.amount == 0.03 and p.stats.ENDURANCE == 1,
        "block: on the server, a blockCost goes to the defender's client")
    isServer = function() return false end
    c.SF.setGuarding(p, false)
end

-- The relay: the active block ability travels with the state; the server checks it's known and fits.
local function relayGuardAbility(c, Player)
    local check, SF, Relay, p = c.check, c.SF, c.Relay, c.p
    local state = Relay.clean({ guardAbility = "sft_parry" })
    check(state and state.guardAbility == "sft_parry" and not Relay.same(state, Relay.clean({ guardAbility = "" })),
        "block: the relay carries the guard's ability")
    check(Relay.clean({ guardAbility = "bad id!" }) == nil, "block: a malformed id is refused")
    local okSnap, snap = pcall(Relay.snapshot, p)
    check(okSnap and snap.guardAbility == "sf_block", "block: a local player's snapshot names the active one ("
        .. tostring(okSnap and snap.guardAbility) .. ")")
    local remote = Facing(Player(4), 5, 5, 1, 0)
    function remote:isLocalPlayer() return false end
    remote.vars = {}
    remote:hold(c.blockKatana, nil)
    remote.recipes = { SFT_Parry = true }
    Relay.apply(remote, Relay.clean({ guardAbility = "sft_parry" }))
    check(SF.getActiveGuardAbility(remote).id == "sft_parry", "block: a remote player's comes from the relay")
    remote:hold(c.blockCrowbar, nil)
    check(SF.getActiveGuardAbility(remote) == nil, "block: ... only while it fits what they hold here")
    remote:hold(c.blockKatana, nil)
    remote.recipes = {}
    check(SF.getActiveGuardAbility(remote) == nil, "block: ... and while they know it here")
end

return function(T)
    for _, field in ipairs({ "check", "SF", "Player", "Item" }) do
        assert(T[field] ~= nil, "test_10_combat_block: T." .. field .. " is required")
    end
    local c = setUp(T)
    local ok, err = pcall(function()
        frameworkBlockListing(c)
        local seen = registerModBlocks(c)
        guardPicks(c)
        raiseAndLower(c, seen)
        local zombie, hit = hitGuard(c, seen)
        frameworkBlockChance(c, zombie, hit)
        frameworkBlockRefusals(c, zombie, hit)
        serverBlockCost(c, hit)
        relayGuardAbility(c, T.Player)
    end)
    tearDown(c.was)
    if not ok then error(err, 0) end
end
