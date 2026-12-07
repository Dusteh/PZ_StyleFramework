-- Project A-Life's NPCs (SF_NpcMods.lua loads this): actors (ProjectALife.HumanDamage.isActor) on zombie bodies
-- ("shells").
--
--   Hits on players   it wounds players with BodyDamage.DamageFromWeapon (caught by SF_Combat), so its shooters are
--                     noted (SF.withAttacker) around the calls that lead there: Combat.resolveAttack,
--                     ModuleGunner.grazePlayer and Executor.woundPlayer. A stopped hit mutes the player's pain cry.
--   Players' hits     it weighs players' blows on its NPCs itself (AIFence.weighBlow, asking AIFence.shield whether
--                     armor stopped one), so guards are asked there too (source "alife_fence"). A hit on its NPC goes
--                     through its own damage (HumanDamage.apply).
--   NPC on NPC        HumanDamage.apply(attacker, target, weapon, scale) asks HumanDamage.shielded(target, zone,
--                     weapon) whether armor stops a blow, and settles it as blocked if so; shielded doesn't say who
--                     struck, so apply notes the attacker while it runs, and guards are asked (source "alife_duel").
--   Ids, fighting     its uid (modData ProjectALifeUID); its combat phase (the ALifeCombatPhase variable, mirrored to
--                     clients): anything but idle, none or exit.
--   Weapons           it builds a loadout each time it puts an NPC in the world: ProfileHydrator.plan(actor) picks the
--                     weapons (plan.weapons.melee, a type name), ProfileHydrator.apply(shell, plan) adds and equips
--                     them. plan rolls the registered weapons (SF.addNpcWeapon) from the uid; apply issues the items.
--                     Its mod loot scan (ModLootData.excludeExact) never hands out the types kept out of loot.
--   Healing           where the world is kept (its Health module is server Lua): its own wound list
--                     (ProjectALife.Health.injuriesOf; the worst open, bleeding one bandaged as its own kits do,
--                     Wounds' injury.b, then applyInjuries and persistInjuries as its splinting does), its bleed-out
--                     ended when nothing bleeds, and its health raised through ShellSimulation.setHealth, which syncs
--                     it A-Life's way. Read from A-Life 42.20 on 2026-11-26; Mend tested in game 2026-11-27.
--   Damage            (SF.damageNpc) A-Life weighs every hit as a share of its full health (AIFence's weighBlow:
--                     before - maximum * hitShare); a spell's share goes the same way, through
--                     ShellSimulation.setHealth, and is recorded as a wound (Health.onEngineHit: its injuries, blood,
--                     barks, and what the NPC does about being hit). Killed (Kill) at none left. Server Lua.
--   Reactions         it runs its NPCs' animations itself (ProjectALife.Animations, synced to clients), so each
--                     reaction is one of its presets (sf_<id>), and while one plays its hit reactions (the preset
--                     reactions, HurtAnim.react) are left out, so a stagger doesn't cut it off.
local SF = require "StyleFramework/SF_Npcs"
local Npcs = SF._Npcs
local wrap, pack = Npcs.wrap, Npcs.pack

local MUTE_MS = 250
local CALM = { [""] = true, idle = true, none = true, exit = true }
local BARE = { ["Base.BareHands"] = true, none = true, [""] = true }

local function present()
    return type(ProjectALife) == "table"
end

local function alifeDamage()
    local A = ProjectALife
    local HumanDamage = type(A) == "table" and A.HumanDamage or nil
    return type(HumanDamage) == "table" and HumanDamage or nil
end

local function animations()
    local A = ProjectALife
    local Animations = type(A) == "table" and A.Animations or nil
    if type(Animations) ~= "table" or type(Animations.apply) ~= "function"
        or type(Animations.registerPreset) ~= "function" then
        return nil
    end
    return Animations
end

local presets = {} -- reaction id -> its preset id, once registered
local function presetFor(Animations, def)
    if presets[def.id] then
        return presets[def.id]
    end
    local preset = "sf_" .. def.id:gsub("[^%w]", "_")
    if not Animations.presetOf or not Animations.presetOf(preset) then
        local ok, refusal = Animations.registerPreset({ id = preset, bumpType = def.bumpType, hidden = true,
            combat = true, timeoutMs = def.ms + 50 })
        if not ok then
            print("[StyleFramework] npc_reaction_refused mod=alife id=" .. def.id .. " reason=" .. tostring(refusal))
            return nil
        end
    end
    presets[def.id] = preset
    return preset
end

SF.registerNpcKind("alife", {
    is = function(character)
        local HumanDamage = alifeDamage()
        return HumanDamage ~= nil and type(HumanDamage.isActor) == "function" and HumanDamage.isActor(character) == true
    end,
    present = present,
    id = function(npc)
        return npc:getModData().ProjectALifeUID
    end,
    hostile = function(npc, other)
        if instanceof(other, "IsoZombie") and not SF.isNpc(other) then
            return true
        end
        if npc.getAttackedBy and npc:getAttackedBy() == other then
            return true
        end
        if other.getAttackedBy and other:getAttackedBy() == npc then
            return true
        end
        if npc.getTarget and npc:getTarget() == other then
            return true
        end
        return false
    end,
    target = function(npc)
        if npc.getTarget then
            local t = npc:getTarget()
            if t and not t:isDead() then return t end
        end
        return npc.getAttackedBy and npc:getAttackedBy() or nil
    end,
    faction = function(npc)
        local md = npc.getModData and npc:getModData() or nil
        local fid = type(md) == "table" and md.ProjectALifeFactionId or nil
        if (fid == nil or fid == "") and npc.getVariableString then
            fid = npc:getVariableString("ALifeFactionId")
        end
        if fid == nil or fid == "" then return nil end
        local idStr = tostring(fid)
        local name = idStr
        local A = rawget(_G, "ProjectALife")
        local cat = type(A) == "table" and A.Catalog or nil
        local cur = type(cat) == "table" and cat.current or nil
        local rec = type(cur) == "table" and type(cur.factions) == "table" and cur.factions[idStr] or nil
        if type(rec) == "table" then
            name = (type(rec.general) == "table" and rec.general.name)
                or (type(rec.about) == "table" and rec.about.title)
                or rec.name or idStr
        end
        return idStr, tostring(name)
    end,
    factions = function()
        local out, seen = {}, {}
        local A = rawget(_G, "ProjectALife")
        local function add(id, name)
            if id == nil or tostring(id) == "" or seen[tostring(id)] then return end
            seen[tostring(id)] = true
            out[#out + 1] = {
                id = tostring(id),
                name = (type(name) == "string" and name ~= "") and name or tostring(id),
            }
        end
        -- Primary: Project A-Life 42.20+ Catalog (ProjectALife.Catalog.current or Catalog.load()).
        local catalog = type(A) == "table" and A.Catalog or nil
        if type(catalog) == "table" then
            local loaded = catalog.current
            if type(loaded) ~= "table" and type(catalog.load) == "function" then
                local ok, res = pcall(catalog.load)
                if ok and type(res) == "table" then loaded = res end
            end
            if type(loaded) == "table" then
                if type(loaded.factionOrder) == "table" then
                    for _, f in ipairs(loaded.factionOrder) do
                        if type(f) == "table" and f.id ~= nil then
                            local label = (type(f.general) == "table" and f.general.name)
                                or (type(f.about) == "table" and f.about.title)
                                or f.name or f.id
                            add(f.id, label)
                        end
                    end
                elseif type(loaded.factions) == "table" then
                    for k, f in pairs(loaded.factions) do
                        if type(f) == "table" then
                            local label = (type(f.general) == "table" and f.general.name)
                                or (type(f.about) == "table" and f.about.title)
                                or f.name or f.id or k
                            add(f.id or k, label)
                        end
                    end
                end
            end
        end
        -- Fallback: legacy/test faction catalog shapes.
        local cat = type(A) == "table" and (A.FactionCatalog or A.Factions) or nil
        if type(cat) == "table" then
            if type(cat.all) == "function" then
                local ok, list = pcall(cat.all)
                if ok and type(list) == "table" then
                    for k, v in pairs(list) do
                        if type(v) == "table" then add(v.id or k, v.name or v.displayName or v.id or k) end
                    end
                end
            elseif type(cat.factions) == "table" then
                for k, v in pairs(cat.factions) do
                    if type(v) == "table" then add(v.id or k, v.name or v.displayName or v.id or k) end
                end
            end
        end
        return out
    end,
    heal = function(npc, share)
        local A = ProjectALife
        local Health, Sim, Wounds = A and A.Health, A and A.ShellSimulation, A and A.Wounds
        if type(Health) ~= "table" or type(Sim) ~= "table"
                or type(Sim.setHealth) ~= "function" then
            return nil
        end
        local data = npc:getModData()
        local hours = type(Health.worldHours) == "function" and Health.worldHours() or 0
        if type(Health.refreshInjuries) == "function" then
            Health.refreshInjuries(data)
        end
        local list = (type(Health.injuriesOf) == "function" and Health.injuriesOf(npc, data)) or {}
        local worst
        local canBleed = type(Wounds) == "table" and type(Wounds.bleeding) == "function"
        for _, injury in ipairs(list) do
            local bleeding = canBleed and Wounds.bleeding(injury, hours)
            local open = bleeding or (not injury.b and (tonumber(injury.s) or 0) > 0)
            if open then
                local better = not worst
                    or (bleeding and not (canBleed and Wounds.bleeding(worst, hours)))
                    or ((tonumber(injury.s) or 0) > (tonumber(worst.s) or 0))
                if better then
                    worst = injury
                end
            end
        end
        if worst then
            worst.b = true
            if tonumber(worst.s) and worst.s > 0 then
                worst.s = math.max(0, worst.s - math.max(10, 40 * share))
            end
            if type(Health.applyInjuries) == "function" then
                Health.applyInjuries(data, list, hours)
            end
            if type(Health.persistInjuries) == "function" then
                Health.persistInjuries(data)
            end
        end
        local stillBleeding = false
        if canBleed then
            for _, injury in ipairs(list) do
                if Wounds.bleeding(injury, hours) then
                    stillBleeding = true
                end
            end
        end
        local bledOut = data.ProjectALifeBleedOutAtMs ~= nil
        if not stillBleeding then
            data.ProjectALifeBleedOutAtMs = nil
        end
        local full = type(Sim.maximumFor) == "function" and tonumber(Sim.maximumFor(npc)) or 0
        local now = type(Sim.trueHealth) == "function" and tonumber(Sim.trueHealth(npc)) or 0
        local raised = full > 0 and now > 0 and now < full
        if raised then
            Sim.setHealth(npc, math.min(full, now + full * share))
        elseif npc.getHealth and npc.setHealth then
            local h = tonumber(npc:getHealth()) or 0
            local cap = full > 0 and full or 1.0
            if h > 0 and h < cap then
                npc:setHealth(math.min(cap, h + cap * share))
                raised = true
            end
        end
        if not worst and not raised and not (bledOut and not stillBleeding) then
            return "not_needed"
        end
        return { closed = worst and tostring(worst.k) or "" }
    end,
    damage = function(npc, attacker, share)
        local A = ProjectALife
        local Sim, Health = A and A.ShellSimulation, A and A.Health
        if type(Sim) ~= "table" or type(Sim.setHealth) ~= "function" then
            return nil
        end
        local full = type(Sim.maximumFor) == "function" and tonumber(Sim.maximumFor(npc)) or 0
        local before = type(Sim.trueHealth) == "function" and tonumber(Sim.trueHealth(npc)) or 0
        if full <= 0 or before <= 0 then
            if npc.getHealth and npc.setHealth then
                local h = tonumber(npc:getHealth()) or 0
                if h <= 0 then return nil end
                local cap = full > 0 and full or math.max(1.0, h)
                local to = h - cap * share
                if to <= 0 then
                    npc:Kill(attacker)
                    return { dead = true }
                end
                npc:setHealth(to)
                return {}
            end
            return nil
        end
        local to = before - full * share
        if to <= 0 then
            npc:Kill(attacker)
            return { dead = true }
        end
        Sim.setHealth(npc, to)
        if type(Health) == "table" and type(Health.onEngineHit) == "function" then
            pcall(Health.onEngineHit, npc, attacker, "Torso_Upper", nil, to, false, nil, false)
        end
        return {}
    end,
    status = function(npc, name, on)
        if name == "fleeing" then
            local Animations = animations()
            if on then
                if npc.setTarget then npc:setTarget(nil) end
                if npc.setUseless then npc:setUseless(true) end
                if Animations then
                    pcall(Animations.apply, npc, "surrender", true)
                end
            else
                if Animations and type(Animations.stopAct) == "function" then
                    pcall(Animations.stopAct, npc)
                end
                if Animations and type(Animations.forget) == "function" then
                    pcall(Animations.forget, npc)
                end
                if npc.setUseless and not npc:isDead() then npc:setUseless(false) end
            end
            return true
        elseif name == "calm" then
            if on and npc.setTarget then npc:setTarget(nil) end
            return true
        end
        return false
    end,
    fighting = function(npc)
        local phase = npc:getVariableString("ALifeCombatPhase")
        return phase ~= nil and not CALM[phase]
    end,
    -- As A-Life presents its own hits: one the NPC's armor stopped lands on the body.
    hit = function(npc, attacker, weapon)
        local HumanDamage = alifeDamage()
        if not attacker or type(HumanDamage.apply) ~= "function" then
            return false
        end
        local applied, dealt, zone, outcome = HumanDamage.apply(attacker, npc, weapon, 1)
        if not applied then
            return false
        end
        local Combat = ProjectALife.Combat
        if type(Combat) == "table" and type(Combat.presentHumanHit) == "function"
            and type(Combat.nowMs) == "function" then
            pcall(Combat.presentHumanHit, npc, attacker, dealt, outcome == "blocked" and "body" or zone, true,
                Combat.nowMs())
        end
        return true
    end,
    react = function(npc, def)
        local Animations = animations()
        local preset = Animations and def.bumpType and presetFor(Animations, def)
        if not preset then
            return false
        end
        pcall(Animations.apply, npc, preset, true)
        return true
    end,
})

local function painCry(source, sound)
    return SF.justStopped(source, MUTE_MS) and type(sound) == "string" and sound:find("PainFrom") ~= nil
end

local wielder = {} -- .value: who struck the blow AIFence.weighBlow is weighing
local striker = {} -- .value: the attacker of the blow HumanDamage.apply is settling

-- plan: an armed NPC's melee weapon becomes a registered one at its chance, rolled from the NPC's uid.
local function arm(plan, actor)
    local weapons = type(plan) == "table" and plan.weapons or nil
    local uid = type(actor) == "table" and actor.uid or nil
    if type(weapons) ~= "table" or uid == nil or weapons.melee == nil or BARE[weapons.melee] then
        return
    end
    local fKey = (type(actor) == "table" and actor.factionId and SF.makeFactionKey)
        and SF.makeFactionKey("alife", actor.factionId) or nil
    local def = Npcs.weaponFor(uid, weapons.melee, fKey)
    if def then
        weapons.melee = def.type
        plan.sfNpcWeapon = def.id
        plan.sfNpcId = tostring(uid)
    end
end

local function installALife()
    local A = ProjectALife
    if type(A) ~= "table" then
        return
    end
    local Fence = A.AIFence
    local HumanDamage = A.HumanDamage
    local Hydrator = A.ProfileHydrator
    local Animations = animations()
    local Hurt = A.HurtAnim
    local done = {
        wrap(A.Combat, "resolveAttack", function(original, actor, shell, ...)
            return SF.withAttacker(shell, original, actor, shell, ...)
        end),
        wrap(A.ModuleGunner, "grazePlayer", function(original, shell, ...)
            return SF.withAttacker(shell, original, shell, ...)
        end),
        wrap(A.Executor, "woundPlayer", function(original, victim, weaponType, issuedWeapon, part, attacker, ...)
            return SF.withAttacker(attacker, original, victim, weaponType, issuedWeapon, part, attacker, ...)
        end),
        wrap(A.AudioPolicy, "playFrom", function(original, source, sound, ...)
            if painCry(source, sound) then
                return
            end
            return original(source, sound, ...)
        end),
        wrap(A.SoundVolume, "playSource", function(original, category, source, name, ...)
            if painCry(source, name) then
                return
            end
            return original(category, source, name, ...)
        end),
        wrap(Fence, "weighBlow", function(original, shell, by, ...)
            return Npcs.during(wielder, by, original, shell, by, ...)
        end),
        wrap(Fence, "shield", function(original, shell, bodyPart, weapon, ...)
            local by = wielder.value
            if by and instanceof(by, "IsoPlayer") then
                local blade = weapon or (type(Fence.heldWeapon) == "function" and Fence.heldWeapon(by)) or nil
                if SF.judgeHit(SF._Combat.hitOf(by, shell, blade, nil, true, "alife_fence")) then
                    return true, true
                end
            end
            return original(shell, bodyPart, weapon, ...)
        end),
        wrap(HumanDamage, "apply", function(original, attacker, ...)
            return Npcs.during(striker, attacker, original, attacker, ...)
        end),
        wrap(HumanDamage, "shielded", function(original, target, zone, weapon, ...)
            local by = striker.value
            if by and instanceof(by, "IsoZombie") and by ~= target
                    and SF.judgeHit(SF._Combat.hitOf(by, target, weapon, nil, true, "alife_duel")) then
                return true
            end
            return original(target, zone, weapon, ...)
        end),
        wrap(Hydrator, "plan", function(original, actor, ...)
            local results = pack(original(actor, ...))
            if results[1] ~= nil and Npcs.hasWeapons() then
                arm(results[1], actor)
            end
            return unpack(results, 1, results.n)
        end),
        wrap(Hydrator, "apply", function(original, shell, plan, ...)
            local results = pack(original(shell, plan, ...))
            local def = results[1] and type(plan) == "table" and plan.sfNpcWeapon and Npcs.weaponById(plan.sfNpcWeapon)
            if def then
                local items = shell:getInventory():getAllTypeRecurse(def.type)
                for i = 0, items:size() - 1 do
                    Npcs.issue(items:get(i), plan.sfNpcId)
                end
            end
            return unpack(results, 1, results.n)
        end),
        Animations ~= nil and wrap(Animations, "apply", function(original, shell, id, ...)
            if shell and Animations.reactions and Animations.reactions[id] == true and SF.npcReacting(shell) then
                return true
            end
            return original(shell, id, ...)
        end) or false,
        wrap(Hurt, "react", function(original, shell, ...)
            if shell and SF.npcReacting(shell) then
                return true
            end
            return original(shell, ...)
        end),
    }
    local Data = A.ModLootData
    local loot = type(Data) == "table" and type(Data.excludeExact) == "table"
    if loot then
        Npcs.onLootKept(function(fullType)
            Data.excludeExact[fullType] = true
        end)
    end
    done[#done + 1] = loot
    Npcs.logPatched("alife", { "Combat.resolveAttack", "ModuleGunner.grazePlayer", "Executor.woundPlayer",
        "AudioPolicy.playFrom", "SoundVolume.playSource", "AIFence.weighBlow", "AIFence.shield", "HumanDamage.apply",
        "HumanDamage.shielded", "ProfileHydrator.plan", "ProfileHydrator.apply", "Animations.apply", "HurtAnim.react",
        "ModLootData.excludeExact" }, done)
end

Npcs.addInstaller("alife", installALife)

return SF
