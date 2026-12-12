-- Characterization tests of the NPC layer (SF_Npcs.lua, SF_NpcReactions.lua): arming (SF.armNpcHolding), finding
-- (SF.characterAt, SF.characterUnderCursor, SF.npcHostile, SF.npcHealthShare, SF.npcTarget), reactions, healing and
-- damage. Loaded by tests/offline.lua (T: check, SF, advanceClock). Its NPC kind ("tnpcs_kind") answers only for
-- this file's fakes while it runs; the globals it stubs (STUBBED) are put back at the end.

local STUBBED = { "instanceof", "getCell", "isServer", "sendServerCommand", "ISCoordConversion", "getMouseXScaled",
    "getMouseYScaled", "getOnlinePlayers", "getNumActivePlayers", "getSpecificPlayer", "print" }

local active, cellBodies, issued = false, {}, {}
local check, SF, Npcs -- T.check, T.SF and SF._Npcs, set when the file runs

-- A fresh capture of what's printed from now on.
local function capture()
    local lines = {}
    print = function(s) lines[#lines + 1] = tostring(s) end
    return lines
end

local Melee = {}
Melee.__index = Melee
function Melee:getFullType() return self.fullType end
function Melee:isRanged() return self.ranged == true end
function Melee:isTwoHandWeapon() return self.twoHand == true end
local function melee(fullType, fields)
    local m = setmetatable(fields or {}, Melee)
    m.fullType, m.tnpcsMelee = fullType, true
    return m
end

local Body = {}
Body.__index = Body
for name, field in pairs({ getX = "x", getY = "y", getZ = "z", getModData = "modData", getPrimaryHandItem = "primary",
    getHitReaction = "hitReaction", getAttackedBy = "attackedBy" }) do
    Body[name] = function(self) return self[field] end
end
for name, field in pairs({ setPrimaryHandItem = "primary", setSecondaryHandItem = "secondary", setBumpType = "bump",
    setBumpDone = "bumpDone", setHitReaction = "hitReaction", setAttackedBy = "attackedBy" }) do
    Body[name] = function(self, v) self[field] = v end
end
function Body:isDead() return self.dead == true end
function Body:isOnFloor() return self.onFloor == true end
function Body:setVariable(k, v) self.vars[k] = v end
function Body:getActionStateName() return self.state or "idle" end
function Body:getOnlineID() return self.onlineId or 0 end
function Body:Kill(by) self.dead, self.killedBy = true, by end
function Body:getInventory()
    local inv, noAdd = self.inventory, self.noAdd
    return {
        getFirstTypeRecurse = function(_, ty)
            for _, it in ipairs(inv) do if it.fullType == ty then return it end end
        end,
        AddItem = function(_, ty)
            if not noAdd then inv[#inv + 1] = melee(ty); return inv[#inv] end
        end,
    }
end

local function newBody(fields)
    local b = setmetatable(fields or {}, Body)
    b.tnpcs = true
    b.x, b.y, b.z = b.x or 0, b.y or 0, b.z or 0
    b.modData, b.vars, b.inventory = b.modData or {}, b.vars or {}, b.inventory or {}
    return b
end

local function fakeInstanceof(old)
    local flags = { IsoSurvivor = "survivor", IsoPlayer = "player", IsoZombie = "zombie" }
    return function(o, cls)
        if type(o) == "table" and o.tnpcs then
            return cls == "IsoGameCharacter" or (flags[cls] ~= nil and o[flags[cls]] == true)
        end
        if type(o) == "table" and o.tnpcsMelee then return cls == "HandWeapon" end
        return old(o, cls)
    end
end

local function fakeCell()
    return {
        getZombieList = function() return cellBodies end,
        getSurvivorList = function() return {} end,
        getGridSquare = function(_, sx, sy, sz)
            local here = {}
            for _, b in ipairs(cellBodies) do
                local at = math.floor(b.x) == sx and math.floor(b.y) == sy and math.floor(b.z) == sz
                if at then here[#here + 1] = b end
            end
            if #here == 0 then return nil end
            local moving = { size = function() return #here end, get = function(_, i) return here[i + 1] end }
            return { getMovingObjects = function() return moving end }
        end,
    }
end

local function registerKind()
    SF.registerNpcKind("tnpcs_kind", {
        is = function(ch) return active and type(ch) == "table" and ch.tnpcsKind == true end,
        present = function() return active end, id = function(n) return n.npcIdValue end,
        react = function(n, def)
            n.reactedWith = def.id
            return n.reactMode == "error" and error("react boom") or n.reactMode == "own"
        end,
        heal = function(n, share)
            n.healShare = share
            return n.healMode == "error" and error("heal boom") or n.healResult
        end,
        healShown = function(n, r) n.healShownWith = r end,
        damage = function(n, attacker, share) n.damageShare = share; return n.damageResult end,
        damageShown = function(n, r) n.damageShownWith = r end, hostile = function(n) return n.hostileAns end,
        healthShare = function(n) return n.shareAns end, target = function(n) return n.directTarget end,
    })
end

local function saw(printed, line, prefix)
    for _, l in ipairs(printed) do
        if l == line or (prefix and l:sub(1, #line) == line) then return true end
    end
    return false
end

-- SF.armNpcHolding ---------------------------------------------------------------------------------------------

-- A new body made of fields, after SF.armNpcHolding(it, id).
local function armed(fields, id)
    local b = newBody(fields)
    SF.armNpcHolding(b, id)
    return b
end

local function armRoll()
    SF.addNpcWeapon("tnpcs_blade", { type = "TNpcs.Blade", chance = 0,
        issue = function(item, npcId) issued[#issued + 1] = tostring(npcId) end })
    check(armed({ dead = true, primary = melee("TNpcs.Blade") }, "d1").modData.SFNpcWeapon == nil,
        "armNpcHolding: a dead NPC is left alone")
    check(armed({}, "b1").modData.SFNpcWeapon == nil, "armNpcHolding: an unarmed NPC doesn't roll")
    check(armed({ primary = melee("Base.Pistol", { ranged = true }) }, "r1").modData.SFNpcWeapon == nil,
        "armNpcHolding: a ranged weapon isn't melee: no roll")
    local trace = SF.trace; SF.trace = true
    local printed = capture()
    local holder = armed({ primary = melee("TNpcs.Blade") }, "h1")
    SF.trace = trace
    check(holder.modData.SFNpcWeapon == "tnpcs_blade" and holder.primary.fullType == "TNpcs.Blade"
        and #holder.inventory == 0 and #issued == 0,
        "armNpcHolding: one already holding a registered type keeps it, nothing new issued")
    check(saw(printed, "[StyleFramework] npc_armed npc=h1 weapon=tnpcs_blade"), "armNpcHolding: the roll is traced")
end

local function armHandBack()
    local swapped = armed({ primary = melee("Base.Axe"), modData = { SFNpcWeapon = "tnpcs_blade" } }, "s1")
    check(swapped.primary.fullType == "TNpcs.Blade" and #swapped.inventory == 1 and issued[1] == "s1"
        and swapped.secondary == nil, "armNpcHolding: one with a weapon holding another melee gets a new one, issued")
    local kept = swapped.primary
    swapped.primary = melee("Base.Axe")
    SF.armNpcHolding(swapped, "s1")
    check(swapped.primary == kept and #swapped.inventory == 1 and #issued == 1,
        "armNpcHolding: ... and is handed back the one it carries")
    local full = armed({ primary = melee("Base.Axe"), modData = { SFNpcWeapon = "tnpcs_blade" }, noAdd = true }, "f1")
    check(full.primary.fullType == "Base.Axe" and #issued == 1, "armNpcHolding: no room for it: keeps its own")
    check(armed({ primary = melee("Base.Axe"), modData = { SFNpcWeapon = false } }, "l1").primary.fullType
        == "Base.Axe", "armNpcHolding: one that lost its roll keeps its own")
    local emptyHanded = armed({ modData = { SFNpcWeapon = "tnpcs_blade" } }, "e1")
    check(emptyHanded.primary == nil and #emptyHanded.inventory == 0,
        "armNpcHolding: one with a weapon but empty hands is left alone")
    check(armed({ primary = melee("Base.Axe"), modData = { SFNpcWeapon = "tnpcs_x" } }, "g1").primary.fullType
        == "Base.Axe", "armNpcHolding: an unknown weapon id changes nothing")
    SF.addNpcWeapon("tnpcs_great", { type = "TNpcs.Great", chance = 0 })
    local two = armed({ primary = melee("Base.Axe"), modData = { SFNpcWeapon = "tnpcs_great" },
        inventory = { melee("TNpcs.Great", { twoHand = true }) } }, "t1")
    check(two.primary.fullType == "TNpcs.Great" and two.secondary == two.primary,
        "armNpcHolding: a two-handed weapon goes in both hands")
end

local function characterAt()
    getCell = function() return nil end
    check(SF.characterAt(0, 0, 0) == nil, "characterAt: no cell, nothing")
    getCell = fakeCell
    check(SF.characterAt("0", 0, 0) == nil and SF.characterAt(0, nil, 0) == nil, "characterAt: x, y must be numbers")
    local near, far = newBody({ x = 1.2, y = 1.2 }), newBody({ x = 1.9, y = 1.9 })
    local upstairs = newBody({ x = 1.0, y = 1.0, z = 1 })
    cellBodies = { far, near, newBody({ x = 1.0, y = 1.0, dead = true }), upstairs, { x = 1, y = 1, z = 0 } }
    check(SF.characterAt(1, 1, 0) == near, "characterAt: the nearest living character, default radius 0.75")
    check(SF.characterAt(1, 1, 0.9) == near and SF.characterAt(1, 1, nil) == near, "characterAt: z floored, 0 if none")
    check(SF.characterAt(1, 1, 1) == upstairs, "characterAt: on its own floor")
    check(SF.characterAt(1, 1, 0, 0.1) == nil, "characterAt: none within a small radius")
    check(SF.characterAt(1, 1, 0, "2", function(o) return o == far end) == far,
        "characterAt: radius as a string; wants must say yes")
    check(SF.characterAt(1, 1, 0, 2, function() return false end) == nil, "characterAt: wants says no to all")
    local twin = newBody({ x = 1.2, y = 1.2 })
    cellBodies = { near, twin }
    check(SF.characterAt(1, 1, 0) == twin, "characterAt: a tie goes to the later one")
    cellBodies = { newBody({ x = 3.5, y = 1 }) }
    check(SF.characterAt(1, 1, 0, 2.6) == cellBodies[1], "characterAt: squares out to ceil(radius) are searched")
    check(SF.characterAt(1, 1, 0, 2.4) == nil, "characterAt: ... and the radius still holds")
    cellBodies = {}
end

local function reactionsRegister()
    local msg = "StyleFramework.registerNpcReaction: expected (id, { bumpType, hitReaction, ms })"
    for _, args in ipairs({ { 1, { ms = 1 } }, { "x" }, { "x", { bumpType = "B" } } }) do
        local ok, err = pcall(SF.registerNpcReaction, args[1], args[2])
        check(not ok and err == msg, "reactions: a bad registration is refused: " .. tostring(err))
    end
    SF.registerNpcReaction("tnpcs.parry", { bumpType = "TParry", hitReaction = "TParryHit", ms = 500 })
    SF.registerNpcReaction("tnpcs.bump", { bumpType = "TBump", ms = 300 })
    SF.registerNpcReaction("tnpcs.hit", { hitReaction = "THit", ms = 300 })
    local def = Npcs.reaction("tnpcs.parry")
    check(def and def.id == "tnpcs.parry" and def.ms == 500 and Npcs.reaction("tnpcs.none") == nil,
        "reactions: registered by id, which the def carries")
    check(saw(Events.OnTick.fns, Npcs.onTick) and saw(Events.OnServerCommand.fns, Npcs.onServerCommand),
        "reactions: the tick and the relay are wired to their events")
end

local function reactionsZombie(T)
    local z = newBody({ zombie = true })
    check(SF.playNpcReaction(z, "tnpcs.none") == false and not SF.npcReacting(z), "reactions: an unknown one doesn't")
    check(SF.playNpcReaction(nil, "tnpcs.parry") == false and not SF.npcReacting(nil), "reactions: no NPC, no reaction")
    check(SF.playNpcReaction(newBody({ zombie = true, dead = true }), "tnpcs.parry") == false
        and SF.playNpcReaction(newBody({ zombie = true, onFloor = true }), "tnpcs.parry") == false,
        "reactions: not for the dead or the floored")
    check(SF.playNpcReaction(z, "tnpcs.parry") == true and z.bump == "TParry" and z.bumpDone == false
        and z.vars.BumpAnimFinished == false, "reactions: a zombie body reacts by BumpType")
    check(SF.npcReacting(z) and SF.npcReacting(z, "tnpcs.parry") and not SF.npcReacting(z, "tnpcs.bump"),
        "reactions: it's reacting, with that one")
    T.advanceClock(500); check(SF.npcReacting(z), "reactions: ... up to its last ms")
    T.advanceClock(1); check(not SF.npcReacting(z), "reactions: ... and not after")
    local h = newBody({ zombie = true })
    check(SF.playNpcReaction(h, "tnpcs.hit") == false and h.bump == nil and SF.npcReacting(h, "tnpcs.hit"),
        "reactions: a zombie body with no BumpType for it doesn't play, but counts as reacting")
end

local function reactionsKind()
    local own = newBody({ tnpcsKind = true, zombie = true, reactMode = "own" })
    check(SF.playNpcReaction(own, "tnpcs.parry") and own.reactedWith == "tnpcs.parry" and own.bump == nil,
        "reactions: its kind plays it its own way")
    local declines = newBody({ tnpcsKind = true, zombie = true, reactMode = "no" })
    check(SF.playNpcReaction(declines, "tnpcs.parry") and declines.reactedWith == "tnpcs.parry"
        and declines.bump == "TParry", "reactions: a kind that declines gets the default")
    local printed = capture()
    local failing = newBody({ tnpcsKind = true, zombie = true, reactMode = "error" })
    check(SF.playNpcReaction(failing, "tnpcs.parry") and failing.bump == "TParry"
        and saw(printed, "[StyleFramework] npc_react_failed id=tnpcs_kind error=", true),
        "reactions: a kind that fails is reported, and gets the default")
end

local function tick(T, ms) -- T.advanceClock(ms), then the reactions' tick
    T.advanceClock(ms)
    Npcs.onTick()
end

local function reactionsSurvivor(T)
    local s = newBody({ survivor = true })
    local ends = {}
    SF.onNpcReactionEnd(function(npc, id, o)
        if npc == s then ends[#ends + 1] = { id = id, how = o.how, ms = o.ms, entered = o.entered } end
    end)
    check(SF.playNpcReaction(s, "tnpcs.parry") and s.hitReaction == "TParryHit" and s.bump == nil,
        "reactions: a survivor reacts by hit reaction")
    s.state = "hitreaction"; tick(T, 50)
    check(#ends == 0, "reactions: ... still on")
    s.hitReaction = ""; tick(T, 50)
    check(#ends == 1 and ends[1].how == "played" and ends[1].id == "tnpcs.parry" and ends[1].ms == 100
        and ends[1].entered == true, "reactions: ended by its node: played")
    s.state = nil
    SF.playNpcReaction(s, "tnpcs.parry"); s.hitReaction = "Other"; tick(T, 0)
    check(ends[2] and ends[2].how == "replaced" and ends[2].ms == 0 and ends[2].entered == false,
        "reactions: another took over: replaced")
    SF.playNpcReaction(s, "tnpcs.parry")
    tick(T, 5000)
    for _ = 1, 9 do tick(T, 100) end
    check(#ends == 2, "reactions: a pause counts at most 100 ms a tick")
    tick(T, 100)
    check(ends[3] and ends[3].how == "stuck" and ends[3].ms == 1100 and s.hitReaction == "",
        "reactions: left on past its clip: ended by the backstop")
    SF.playNpcReaction(s, "tnpcs.parry"); SF.playNpcReaction(s, "tnpcs.parry")
    s.dead = true; tick(T, 0); tick(T, 0)
    check(#ends == 4 and ends[4].how == "stuck" and s.hitReaction == "", "reactions: a dead one is ended, once")
    check(SF.playNpcReaction(newBody({ survivor = true }), "tnpcs.bump") == false,
        "reactions: a survivor body needs a hit reaction")
    local p = newBody({ player = true })
    check(SF.playNpcReaction(p, "tnpcs.hit") and p.hitReaction == "THit", "reactions: so does a player body")
    p.hitReaction = ""; tick(T, 0)
end

local function reactionsTrace(T)
    local trace = SF.trace; SF.trace = true
    local printed = capture()
    SF.playNpcReaction(newBody({ zombie = true, tnpcsKind = true, npcIdValue = "z9" }), "tnpcs.parry")
    local s = newBody({ survivor = true, tnpcsKind = true, npcIdValue = "s9", state = "hitreaction" })
    SF.playNpcReaction(s, "tnpcs.parry")
    s.hitReaction = ""; tick(T, 40)
    SF.trace = trace
    check(saw(printed, "[StyleFramework] npc_reaction id=tnpcs.parry npc=z9 played=true"),
        "reactions: a reaction is traced")
    check(saw(printed, "[StyleFramework] npc_reaction_end id=tnpcs.parry npc=" .. tostring(SF.npcId(s))
        .. " how=played ms=40 entered=true"), "reactions: ... and its end")
end

local function reactionsServer()
    isServer = function() return true end
    local sent = {}
    sendServerCommand = function(m, c, a) sent[#sent + 1] = { m, c, a } end
    local s = newBody({ survivor = true, onlineId = 7 })
    check(SF.playNpcReaction(s, "tnpcs.parry") == true and s.hitReaction == nil and sent[1] and
        sent[1][1] == "StyleFramework" and sent[1][2] == "npcReaction" and sent[1][3].id == 7 and
        sent[1][3].reaction == "tnpcs.parry" and SF.npcReacting(s), "reactions: the server relays a survivor's")
    check(SF.playNpcReaction(newBody({ survivor = true }), "tnpcs.bump") == false and #sent == 1,
        "reactions: ... only one with a hit reaction")
    local z = newBody({ zombie = true })
    check(SF.playNpcReaction(z, "tnpcs.parry") and z.bump == "TParry" and #sent == 1,
        "reactions: the server plays a zombie body's itself")
    isServer = function() return false end
end

local function reactionsRelay(T)
    getCell = fakeCell
    local target = newBody({ survivor = true, tnpcsKind = true, onlineId = 5 })
    local other = newBody({ survivor = true, tnpcsKind = true, onlineId = 6 })
    cellBodies = { target, other }
    -- Other files' NPC kinds may hand over bodies without an online id: lent one while this runs.
    local lent = {}
    SF.forEachBody(function(b) if not b.getOnlineID then b.getOnlineID, lent[#lent + 1] = Body.getOnlineID, b end end)
    local args = { id = 5, reaction = "tnpcs.parry" }
    for _, bad in ipairs({ { "Other", "npcReaction", args }, { "StyleFramework", "other", args },
        { "StyleFramework", "npcReaction", "x" },
        { "StyleFramework", "npcReaction", { id = "5", reaction = "tnpcs.parry" } },
        { "StyleFramework", "npcReaction", { id = 5, reaction = "tnpcs.none" } } }) do
        Npcs.onServerCommand(bad[1], bad[2], bad[3])
    end
    check(target.hitReaction == nil and not SF.npcReacting(target), "reactions: a client ignores a bad relay")
    Npcs.onServerCommand("StyleFramework", "npcReaction", args)
    check(target.hitReaction == "TParryHit" and SF.npcReacting(target, "tnpcs.parry") and other.hitReaction == nil,
        "reactions: a client plays the relayed reaction on that NPC")
    for _, b in ipairs(lent) do b.getOnlineID = nil end
    target.hitReaction = ""
    tick(T, 0)
    cellBodies = {}
end

-- show(n, result) hands its kind's hook the result, {} for nil; nothing for no NPC.
local function shows(show, n, field, what)
    local shown = { a = 1 }
    show(n, shown)
    local first = n[field]
    show(n); show(nil); show(newBody({}))
    check(first == shown and type(n[field]) == "table" and n[field] ~= shown, what .. ": its kind's, {} for nil")
end

local function healing()
    check(select(2, SF.healNpc(nil, 0.5)) == "not_needed"
        and select(2, SF.healNpc(newBody({ dead = true, tnpcsKind = true }), 0.5)) == "not_needed",
        "healNpc: none or dead: not needed")
    check(select(2, SF.healNpc(newBody({}), 0.5)) == "no_heal", "healNpc: not an NPC: no heal")
    local n = newBody({ tnpcsKind = true, healResult = { hp = 1 } })
    local quiet = capture()
    SF.healNpc(n, 0.5)
    check(#quiet == 0, "healNpc: prints nothing unless SF.trace is on")
    local trace = SF.trace; SF.trace = true
    local printed = capture()
    local ok, r = SF.healNpc(n, 2)
    check(ok == true and r == n.healResult and n.healShare == 1
        and saw(printed, "[StyleFramework] npc_healed mod=tnpcs_kind share=1.00"), "healNpc: healed, share clamped")
    SF.healNpc(n, "x")
    check(n.healShare == 0 and saw(printed, "[StyleFramework] npc_healed mod=tnpcs_kind share=0.00"),
        "healNpc: a bad share is none")
    SF.trace = trace
    for _, case in ipairs({ { nil, "no_heal" }, { "not_needed", "not_needed" }, { 5, "5" }, { {}, "failed", 1 } }) do
        n.healResult, n.healMode = case[1], case[3] and "error"
        local okR, why = SF.healNpc(n, 0.5)
        check(okR == false and why == case[2], "healNpc: its kind answered " .. case[2])
    end
    shows(SF.showNpcHeal, n, "healShownWith", "showNpcHeal")
end

local function bodyDamageOf(health, fails)
    return function()
        return {
            ReduceGeneralHealth = function(self, v)
                if fails then error("body boom") end
                self.h = (self.h or health) - v
            end,
            getOverallBodyHealth = function(self) return self.h or health end,
        }
    end
end

local function damage()
    check(select(2, SF.damageNpc(nil, nil, 0.5)) == "dead"
        and select(2, SF.damageNpc(newBody({ dead = true }), nil, 0.5)) == "dead", "damageNpc: none or dead")
    check(select(2, SF.damageNpc(newBody({}), nil, 0.5)) == "not_npc", "damageNpc: not an NPC")
    local n = newBody({ tnpcsKind = true, damageResult = { hit = 1 } })
    local quiet = capture()
    SF.damageNpc(n, nil, 0.25)
    check(#quiet == 0, "damageNpc: prints nothing unless SF.trace is on")
    local trace = SF.trace; SF.trace = true
    local printed = capture()
    local ok, r = SF.damageNpc(n, nil, 0.25)
    check(ok == true and r == n.damageResult and n.damageShare == 0.25
        and saw(printed, "[StyleFramework] npc_damaged mod=tnpcs_kind share=0.25"), "damageNpc: its kind's way")
    SF.damageNpc(n, nil, 3)
    check(n.damageShare == 1, "damageNpc: share clamped")
    local attacker = newBody({})
    local b = newBody({ tnpcsKind = true, damageResult = "nope", getBodyDamage = bodyDamageOf(100) })
    local okB, rB = SF.damageNpc(b, attacker, 0.3)
    check(okB == true and type(rB) == "table" and next(rB) == nil and b.attackedBy == attacker and not b.dead
        and saw(printed, "[StyleFramework] npc_damaged mod=tnpcs_kind share=0.30 via=body"),
        "damageNpc: else through its body damage")
    SF.trace = trace
    local k = newBody({ tnpcsKind = true, getBodyDamage = bodyDamageOf(50) })
    SF.damageNpc(k, attacker, 0.6)
    check(k.dead and k.killedBy == attacker, "damageNpc: none left kills it")
    check(select(2, SF.damageNpc(newBody({ tnpcsKind = true }), nil, 0.2)) == "no_damage", "damageNpc: no body damage")
    local f = newBody({ tnpcsKind = true, getBodyDamage = bodyDamageOf(100, true) })
    check(select(2, SF.damageNpc(f, nil, 0.2)) == "failed", "damageNpc: its body damage failed")
    local h = newBody({ tnpcsKind = true, getBodyDamage = bodyDamageOf(50) })
    check(SF.npcWouldDie(h, attacker, 0.5) and not SF.npcWouldDie(h, attacker, 0.4)
        and not SF.npcWouldDie(newBody({}), attacker, 1) and not SF.npcWouldDie(h, attacker, 0), "npcWouldDie")
    check(SF.killNpc(h, attacker) and h.dead and h.killedBy == attacker and not SF.killNpc(h, attacker),
        "killNpc: dead, the attacker's kill, once")
    shows(SF.showNpcDamage, n, "damageShownWith", "showNpcDamage")
end

local function cursor()
    ISCoordConversion = nil
    check(SF.characterUnderCursor(newBody({})) == nil, "characterUnderCursor: no ISCoordConversion, nothing")
    getCell = fakeCell
    getMouseXScaled, getMouseYScaled = function() return 10 end, function() return 20 end
    ISCoordConversion = { ToWorld = function(mx, my, h) return 5 + h * 10, 5 end }
    local me, chest = newBody({ x = 5, y = 5 }), newBody({ x = 8.1, y = 5 })
    local head = newBody({ x = 11.05, y = 5 })
    cellBodies = { me, chest, head }
    check(SF.characterUnderCursor(nil) == nil, "characterUnderCursor: no character, nothing")
    check(SF.characterUnderCursor(me) == head, "characterUnderCursor: the nearest over all heights, not itself")
    check(SF.characterUnderCursor(me, function(o) return o ~= head end) == chest, "characterUnderCursor: wants")
    ISCoordConversion = { ToWorld = function() error("no") end }
    check(SF.characterUnderCursor(me) == nil, "characterUnderCursor: a failing ToWorld finds nothing")
    cellBodies = {}
end

local function hostility()
    local n, o = newBody({ tnpcsKind = true }), newBody({})
    check(not SF.npcHostile(nil, o) and not SF.npcHostile(n, nil) and not SF.npcHostile(n, n)
        and not SF.npcHostile(n, newBody({ dead = true, zombie = true })), "npcHostile: none, itself or dead: no")
    local attacking, attacked = newBody({ attackedBy = n }), newBody({})
    local cases = { { true, o, true }, { false, newBody({ zombie = true }), false },
        { "yes", newBody({ zombie = true }), true }, { "yes", newBody({ zombie = true, tnpcsKind = true }), false },
        { nil, attacking, true }, { nil, newBody({}), false } }
    for i, case in ipairs(cases) do
        n.hostileAns = case[1]
        check(SF.npcHostile(n, case[2]) == case[3], "npcHostile: case " .. i)
    end
    n.attackedBy = attacked
    check(SF.npcHostile(n, attacked) == true, "npcHostile: one attacking it is")
    check(SF.npcHealthShare(nil) == 1, "npcHealthShare: none is whole")
    local bd = function() return { getOverallBodyHealth = function() return 40 end } end
    local shares = { { 1.5, nil, nil, 1 }, { -0.2, nil, nil, 0 }, { 0.4, nil, nil, 0.4 }, { nil, nil, nil, 1 },
        { nil, bd, nil, 0.4 }, { nil, function() end, function() return 0.7 end, 0.7 },
        { nil, nil, function() return "x" end, 1 } }
    for i, case in ipairs(shares) do
        n.shareAns, n.getBodyDamage, n.getHealth = case[1], case[2], case[3]
        check(SF.npcHealthShare(n) == case[4], "npcHealthShare: case " .. i)
    end
end

local function targeting()
    getCell = fakeCell
    local clearWas, clear = SF.clearLine, true
    SF.clearLine = function() return clear end
    local n = newBody({ tnpcsKind = true })
    check(SF.npcTarget(nil) == nil and SF.npcTarget(newBody({ dead = true })) == nil, "npcTarget: none or dead")
    local z1, z2 = newBody({ zombie = true, x = 3 }), newBody({ zombie = true, x = 2 })
    local farZ = newBody({ zombie = true, x = 11 })
    cellBodies = { n, z1, z2, newBody({ zombie = true, x = 1, z = 1 }), farZ }
    check(SF.npcTarget(n) == z2, "npcTarget: the nearest hostile on its floor in range")
    check(SF.npcTarget(n, 1.5) == nil and SF.npcTarget(n, "20") == z2, "npcTarget: range")
    clear = false
    check(SF.npcTarget(n) == nil, "npcTarget: only in sight")
    clear = true
    n.directTarget = z1
    check(SF.npcTarget(n) == z1, "npcTarget: its kind's own target, when eligible")
    n.directTarget = farZ
    check(SF.npcTarget(n) == z2, "npcTarget: ... else the nearest")
    n.directTarget = nil
    local p = newBody({ player = true, x = 1, attackedBy = n })
    getNumActivePlayers, getSpecificPlayer = function() return 1 end, function() return p end
    check(SF.npcTarget(n) == p and SF.npcTarget(n, 10, false) == z2, "npcTarget: local players, unless not allowed")
    getNumActivePlayers = nil
    getOnlinePlayers = function() return { size = function() return 1 end, get = function() return p end } end
    check(SF.npcTarget(n) == p, "npcTarget: online players")
    SF.clearLine = clearWas
    cellBodies = {}
end

return function(T)
    assert(type(T) == "table", "test_npcs: T is required")
    local was = {}
    for _, name in ipairs(STUBBED) do was[name] = _G[name] end
    instanceof = fakeInstanceof(instanceof)
    isServer = function() return false end
    getOnlinePlayers, getNumActivePlayers, getSpecificPlayer = nil, nil, nil
    check, SF = T.check, T.SF
    Npcs = SF._Npcs
    registerKind()
    active = true
    local ok, err = pcall(function()
        for _, part in ipairs({ armRoll, armHandBack, characterAt, reactionsRegister, reactionsZombie, reactionsKind,
            reactionsSurvivor, reactionsTrace, reactionsServer, reactionsRelay, healing, damage, cursor, hostility,
            targeting }) do
            part(T)
        end
    end)
    active = false
    cellBodies = {}
    for _, name in ipairs(STUBBED) do _G[name] = was[name] end
    if not ok then error(err, 0) end
end
