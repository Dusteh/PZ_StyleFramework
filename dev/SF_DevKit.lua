-- Style Framework dev kit (never ships; ./deploy.sh copies it in, --release leaves it out). Registers sample
-- styles for each hand slot that print when they switch, so the selector can be watched in game with -debug:
--
--   SFDevKit.status()            each slot: what it holds, its candidates, its pick and its active style
--   SFDevKit.choose(slot, id)    pick a style for what the slot holds now ("primary", "secondary", "both")
--   SFDevKit.toggle(id)          enable / disable a style
--   SFDevKit.trace(on)           the framework's own trace lines
--   SFDevKit.give()              a katana, a nightstick and a flashlight, to try the sample styles
--   SFDevKit.enhancements()      each progression track: "<trackId>: points=<n> unlocked=<n> equipped=<list>" for
--                                you. The dev kit registers "sfdev_track" (the katana; slots at 2 and 4 points)
--                                and the enhancement "sfdev_enh" for it
--   SFDevKit.grantProgression(trackId, amount)  add points on a track to you
--   SFDevKit.attacks()           the attacking style, the next move, heavy mode, endurance and fatigue
--   SFDevKit.npcAdapter(name, on)  switch an NPC mod's adapter (echoes, alife, bandits) off (false) or on: its
--                                patches call the mod straight through, to tell its bugs from ours
--   SFDevKit.spark()             the dev ability, Dev: Spark (Abilities tab, "Dev kit" group): a projectile that
--                                says where it landed, costing 1% endurance and 1 dev charge (5, refilled here),
--                                2 s cooldown. Put it in a slot and press the slot's key, with the aim held and not.
--   SFDevKit.aimWatch(seconds)   for that long (default 15), each half second while you hold the aim: where a
--                                projectile would go (SF.abilityAimPoint), and how many degrees its way is off the
--                                game's own aim (getAimVector). A few degrees at most when it matches the reticle.
--   SFDevKit.spawnNpc()          a friendly A-Life NPC 3 tiles east (needs Project A-Life); nil, why otherwise. Its
--                                tests hurt it, and a hurt NPC may still turn on you
--   (death report)               when the player dies, Zomboid/Lua/DeathReport.log (and the console): the last
--                                damage by type, health and each hurt body part, bleeding, sickness, the attacker,
--                                and every character within 15 tiles
--   SFDevKit.spawnKind(kind)    one NPC of an NPC mod ("alife", "bandits", "echoes", "knoxbound") a few tiles east,
--                                friendly where the mod allows; nil, why when it isn't loaded or refuses.
--                                SFDevKit.nearestOfKind(kind, radius) finds one.
--   SFDevKit.guardAbilities()    the block abilities you know (SF_Block.lua), which fit what you hold, your pick,
--                                and the one the guard uses now
--   SFDevKit.guardAbility(id)    pick the block ability your guard uses ("sf_block", "photonsword_guard",
--                                "awakened_ward"...); no id clears the pick (the guard then takes the best fit)
--   SFDevKit.testAll()           every powers mod's in-game tests, one after another (Awakened's AWKTest, Photon
--                                Sword's PSTest, not its A-Life duels): before each, one NPC of every loaded NPC mod
--                                spawned if none is within 7 tiles, so the NPC tests run; then each mod's
--                                hand-testing setup (spells and powers learned, tainted
--                                water, a sick and overheated body, lost health). A summary at the end.
--                                Mods join with SFDevRuns[name] = { order, start(), busy(), counts(), after() }.
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Abilities"

SFDevKit = {}

local function say(message)
    print("[SFDevKit] " .. message)
end

local function sample(definition)
    definition.group = "Dev kit"
    definition.onActivate = function(character, slot)
        say(slot .. ": " .. definition.id .. " active")
        character:setHaloNote(definition.name)
    end
    definition.onDeactivate = function(_, slot)
        say(slot .. ": " .. definition.id .. " inactive")
    end
    SF.registerStyle(definition)
end

-- Each style lists exactly the items it accepts. The swords here are the dev kit's own list; the block after
-- adds more, the way another mod would.
local SWORDS = { "Base.Katana", "Base.Machete" }

-- Both hands: unarmed, and two sword styles so a pick has something to do.
sample{ id = "sf_dev_unarmed", slot = "both", name = "Dev: Unarmed", items = { "empty" },
    description = "Both hands empty." }
sample{ id = "sf_dev_blade_both", slot = "both", name = "Dev: Two-handed blade", items = SWORDS, priority = 1,
    description = "A sword in both hands. Priority 1: the default." }
sample{ id = "sf_dev_blade_both_alt", slot = "both", name = "Dev: Two-handed blade (alt)", items = SWORDS,
    description = "A sword in both hands. Enable it to pick it over the default." }

-- The katana in both hands, with attacks: a three-cut chain and a heavy cut. Its moves are the AnimSet nodes in
-- dev/AnimSets/player/melee/2handed, which extend the game's own swing and name the game's clips (stand-ins until
-- the style has its own). Priority 2: the default for a katana in both hands.
sample{ id = "sf_dev_katana", slot = "both", name = "Dev: Katana", items = { "Base.Katana" }, priority = 2,
    description = "Swing in a chain of three cuts. Heavy attacks on (Caps Lock): a heavy cut that costs stamina " ..
        "and tires you.",
    attacks = {
        combo = { "cut1", "cut2", "cut3" },
        clips = { cut1 = "Bob_AttackBat01_Hit", cut2 = "Bob_AttackBat03_Hit", cut3 = "Bob_AttackBat02_Hit" },
        window = 1.0,
        heavy = { move = "heavy", endurance = 0.08, fatigue = 0.004 },
        onSwing = function(character, slot, move)
            say("swing: " .. move .. " (" .. slot .. ")")
        end,
    },
}

-- Main hand: two sword styles, and an empty main hand (when the off hand holds something).
sample{ id = "sf_dev_blade_main", slot = "primary", name = "Dev: One-handed blade", items = SWORDS,
    priority = 1, description = "A sword in the main hand. Priority 1: the default." }
sample{ id = "sf_dev_blade_main_alt", slot = "primary", name = "Dev: One-handed blade (alt)", items = SWORDS,
    description = "A sword in the main hand. Enable it to pick it over the default." }
sample{ id = "sf_dev_main_empty", slot = "primary", name = "Dev: Free main hand", items = { "empty" },
    description = "An empty main hand while the off hand holds something." }

-- Off hand: a flashlight, or empty. Anything else there gets the game's default behavior.
sample{ id = "sf_dev_torch", slot = "secondary", name = "Dev: Flashlight", items = { "Base.HandTorch" },
    description = "A flashlight in the off hand." }
sample{ id = "sf_dev_off_empty", slot = "secondary", name = "Dev: Free off hand", items = { "empty" },
    description = "An empty off hand while the main hand holds something." }

-- As if from another mod that depends on Style Framework: it adds its items to styles it doesn't own. The baton's
-- items arrive before the baton style registers, to show load order doesn't matter.
SF.acceptItems("sf_dev_baton", { "Base.Nightstick" })
for _, id in ipairs({ "sf_dev_blade_both", "sf_dev_blade_both_alt", "sf_dev_blade_main", "sf_dev_blade_main_alt" }) do
    SF.acceptItems(id, { "Base.CrudeSword", "Base.Sword", "Base.Sword_Scrap" })
end
sample{ id = "sf_dev_baton", slot = "primary", name = "Dev: Baton", items = { "Base.Baton_Dev_Missing" },
    description = "A nightstick in the main hand (added by acceptItems before this style registered). It also " ..
        "lists an item that doesn't exist, so the log shows the warning." }

local function player()
    return getSpecificPlayer(0)
end

function SFDevKit.status()
    local character = player()
    local loadout = SF.getLoadout(character)
    for location, item in pairs(loadout.worn) do
        say("worn " .. location .. ": " .. item:getFullType())
    end
    for _, slot in ipairs(SF.SLOTS) do
        local held = loadout.slots[slot]
        if not held.live then
            say(slot .. ": not in use")
        else
            local names = {}
            for _, style in ipairs(SF.getCandidates(character, slot, loadout)) do
                names[#names + 1] = style.id .. " (" .. style.priority .. ")"
            end
            local active = SF.getActiveStyle(character, slot)
            say(slot .. ": " .. SF.itemKey(held.item) .. "; candidates " ..
                (#names > 0 and table.concat(names, ", ") or "none") .. "; pick " ..
                tostring(SF.getPick(character, slot)) .. "; active " .. (active and active.id or "none") ..
                "; " .. SF.VARIABLES[slot] .. "=" .. tostring(character:getVariableString(SF.VARIABLES[slot])))
        end
    end
    local disabled = {}
    for _, style in ipairs(SF.getStyles()) do
        if not SF.isEnabled(character, style.id) then
            disabled[#disabled + 1] = style.id
        end
    end
    say("disabled: " .. (#disabled > 0 and table.concat(disabled, ", ") or "none"))
end

function SFDevKit.guardAbilities()
    require "StyleFramework/SF_Block"
    local p = player()
    local item = SF.guardItem(p)
    local active = SF.getActiveGuardAbility(p)
    say("guard item: " .. tostring(item and item:getFullType()) .. "; pick: " .. tostring(SF.getGuardAbilityId(p))
        .. "; in use: " .. tostring(active and active.id))
    for _, ability in ipairs(SF.knownBlockAbilities(p)) do
        say(string.format("  %s (%s) fits=%s auto=%s", ability.id, getText(ability.name),
            tostring(SF._Block.fits(ability, p, item)), tostring(ability.auto)))
    end
end

function SFDevKit.guardAbility(id)
    require "StyleFramework/SF_Block"
    local p = player()
    if SF.setGuardAbility(p, id) then
        local active = SF.getActiveGuardAbility(p)
        say("guard pick: " .. tostring(id) .. "; in use with what you hold: " .. tostring(active and active.id))
    else
        say("not a block ability you know: " .. tostring(id) .. " (SFDevKit.guardAbilities() lists them)")
    end
end

function SFDevKit.choose(slot, id)
    SF.choose(player(), slot, id)
    SFDevKit.status()
end

function SFDevKit.toggle(id)
    local character = player()
    SF.setEnabled(character, id, not SF.isEnabled(character, id))
    say(id .. (SF.isEnabled(character, id) and " enabled" or " disabled"))
end

function SFDevKit.attacks()
    local character = player()
    local style, slot = SF.getAttackStyle(character)
    local stats = character:getStats()
    say("attacking style: " .. (style and (style.id .. " (" .. slot .. ")") or "none") .. "; next move: " ..
        SF.getNextMove(character) .. "; heavy " .. (SF.isHeavyMode(character) and "on" or "off") ..
        "; endurance " .. string.format("%.3f", stats:get(CharacterStat.ENDURANCE)) .. ", fatigue " ..
        string.format("%.3f", stats:get(CharacterStat.FATIGUE)))
    -- The chain: the player's own (if set), the steps the swings go through now, the next step's grip, the guard
    -- pose; and what the animation system really holds.
    local chain = SF.getChain(character)
    local steps, source = SF.getCombo(character)
    local refs = {}
    for _, step in ipairs(steps or {}) do
        refs[#refs + 1] = step.ref .. "[" .. tostring(step.grip) .. "]"
    end
    local nextStep = SF.getNextStep(character)
    local pose = SF.getGuardPose(character, character:getPrimaryHandItem())
    say("chain set: " .. (chain and table.concat(chain, ", ") or "none") .. "; source: " .. tostring(source) ..
        "; swings go through: " .. table.concat(refs, ", ") .. "; next: " ..
        (nextStep and (nextStep.ref .. " grip " .. tostring(nextStep.grip)) or "none") ..
        "; guard pose: " .. (pose and pose.id or "none") .. "; SFMove variable=" ..
        tostring(character:getVariableString("SFMove")))
end

function SFDevKit.trace(on)
    SF.trace = on ~= false
end

function SFDevKit.give()
    local inventory = player():getInventory()
    inventory:AddItem("Base.Katana")
    inventory:AddItem("Base.HandTorch")
    inventory:AddItem("Base.Nightstick")
    say("added a katana, a nightstick and a flashlight")
end

-- A dev progression track for the katana (slots unlocked at 2 and 4 points) and a dev enhancement for it
-- (SF_Enhancements.lua, loaded with the shared Lua before this). SFTest.enhancements() uses them.
SFDevKit.TRACK = "sfdev_track"
SFDevKit.ENHANCEMENT = "sfdev_enh"
SF.registerProgressionTrack{ id = SFDevKit.TRACK, name = "Dev: Katana track", thresholds = { 2, 4 },
    items = { "Base.Katana" } }
SF.registerEnhancement{ id = SFDevKit.ENHANCEMENT, name = "Dev: Keen edge", target = SFDevKit.TRACK,
    description = "Does nothing: the dev kit's enhancement, to equip in the dev track's slots." }

-- One line per progression track: "<trackId>: points=<n> unlocked=<n> equipped=<ids or none>".
local function enhancementLine(character, trackId)
    local prog = SF.getProgression(character, trackId) or { points = 0, unlockedSlots = 0 }
    local equipped = SF.getEquippedEnhancements(character, trackId) or {}
    return string.format("%s: points=%d unlocked=%d equipped=%s", trackId, prog.points, prog.unlockedSlots,
        #equipped > 0 and table.concat(equipped, ",") or "none")
end

-- Each track's points, unlocked slots and equipped enhancements for the local player; returns the lines.
function SFDevKit.enhancements()
    local character = player()
    local ids = {}
    for id in pairs(SF.ProgressionTracks or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local lines = {}
    for _, id in ipairs(ids) do
        lines[#lines + 1] = enhancementLine(character, id)
        say(lines[#lines])
    end
    if #ids == 0 then say("no progression tracks registered") end
    return lines
end

-- Add amount (default the track's pointsPerUse) points on a track to the local player.
function SFDevKit.grantProgression(trackId, amount)
    if not SF.getProgressionTrack(trackId) then
        say("no progression track " .. tostring(trackId))
        return nil
    end
    local points, unlocked = SF.addProgressionPoints(player(), trackId, amount)
    say(string.format("%s: +%s, points=%s unlocked=%s", trackId, tostring(amount), tostring(points),
        tostring(unlocked)))
    return points, unlocked
end

-- An NPC mod's adapter off (on = false) or back on, for comparing the mod's NPCs without Style Framework's patches.
-- Its wraps pass straight through while it's off; what it registered at install (its kind, A-Life's loot exclusions)
-- stays. NPCs the mod already built keep what the adapter gave them (A-Life's armed loadouts, for one).
function SFDevKit.npcAdapter(name, on)
    local Npcs = require("StyleFramework/SF_NpcMods")._Npcs
    if not Npcs.setAdapter(name, on ~= false) then
        local names = {}
        for _, installer in ipairs(Npcs.installers) do names[#names + 1] = installer.name end
        say("no NPC adapter " .. tostring(name) .. " (there's " .. table.concat(names, ", ") .. ")")
        return false
    end
    say("NPC adapter " .. name .. (on ~= false and " on" or " off: its patches pass straight through"))
    return true
end

-- Abilities: a dev resource and a dev ability, so the shared slots, keys, costs, cooldown and projectile aim can be
-- tried (and SFTest.run() checks them). Known to everyone while the dev kit is in; single player.
SFDevKit.CHARGE = 5
SFDevKit.charge = SFDevKit.CHARGE
SFDevKit.sparks = {} -- where each Dev: Spark landed (its server side): { x, y, aimed }

SF.registerResource("sf_dev_charge", {
    name = "Dev charge",
    get = function() return SFDevKit.charge end,
    spend = function(_, amount) SFDevKit.charge = SFDevKit.charge - amount end,
    format = function(amount) return tostring(amount) end,
})

SF.registerAbility{
    id = "sf_dev_spark", group = "Dev kit", name = "Dev: Spark",
    description = "Lands where you aim while the aim is held, else straight ahead, and says where.",
    colour = { 1.0, 0.8, 0.3 },
    known = function() return true end,
    range = 12, projectile = true, cooldown = 2,
    cost = { endurance = 0.01, sf_dev_charge = 1 },
    aim = function(_, _, point)
        return nil, { x = point.x, y = point.y, z = point.z, aimed = point.aimed }
    end,
    server = function(_, _, at, data)
        SFDevKit.sparks[#SFDevKit.sparks + 1] = { x = at.x, y = at.y, aimed = data.aimed == true }
    end,
    show = function(caster, _, at, data)
        local where = string.format("%.1f, %.1f", at.x, at.y)
        say("spark at " .. where .. (data.aimed and " (aimed)" or " (ahead)"))
        if caster then
            caster:setHaloNote("Spark " .. (data.aimed and "aimed" or "ahead") .. " at " .. where)
        end
    end,
}

-- A sample technique (SF_Techniques.lua): its swings play the chain, its onHit says each hit. Slot it and swing.
SFDevKit.techHits = {}
SF.registerAbility{
    id = "sf_dev_slash", group = "Dev kit", name = "Dev: Slash",
    description = "A technique: your swings play its chain (edit it from the SF HK chain button); each hit is counted.",
    colour = { 0.4, 0.9, 0.6 },
    known = function() return true end,
    moves = { "sf.1h_side", "sf.2h_overhead", "sf.1h_uppercut" },
    cooldown = 1, cost = { endurance = 0.02 },
    onHit = function(caster, target, _, data)
        SFDevKit.techHits[#SFDevKit.techHits + 1] = data.damage
        say("tech hit " .. tostring(data.damage))
    end,
}

-- Puts Dev: Slash in a slot (default 2) to try a technique by hand.
function SFDevKit.tech(slot)
    local p = player()
    if SF.setAbilitySlot(p, slot or 2, "sf_dev_slash") then
        say("Dev: Slash in slot " .. (slot or 2) .. "; use it, then swing")
    end
end

-- Refills the dev charge and puts Dev: Spark in slot 1 (or slot).
function SFDevKit.spark(slot)
    SFDevKit.charge = SFDevKit.CHARGE
    local p = player()
    if SF.setAbilitySlot(p, slot or 1, "sf_dev_spark") then
        local key = SF.abilitySlotKeyName and SF.abilitySlotKeyName(slot or 1) or ""
        say("Dev: Spark in slot " .. (slot or 1) .. (key ~= "" and (" [" .. key .. "]") or "") .. ", charge " ..
            SFDevKit.charge)
    end
end

-- Opens the character window's Styles tab on its sections (the per-input page).
function SFDevKit.styles()
    local p = player()
    if SF.openAbilitiesTab and SF.openAbilitiesTab(p) then
        local w = getPlayerInfoPanel(p:getPlayerNum())
        if w and w.sfStylePage then w.sfStylePage:setView("main") end
        say("Styles tab open")
    end
end

-- Opens the Styles tab's ability picker (on a slot's row if given).
function SFDevKit.abilities(slot)
    local p = player()
    if SF.openAbilitiesTab and SF.openAbilitiesTab(p) then
        local w = getPlayerInfoPanel(p:getPlayerNum())
        if w and w.sfStylePage then w.sfStylePage:openAbilities(slot) end
        say("ability picker open" .. (slot and (" (slot " .. slot .. ")") or ""))
    end
end

-- Dodges (SF_Dodge.lua) while aiming: left, right, front or back (default back).
function SFDevKit.dodge(dir)
    local p = player()
    if SF.dodge and SF.dodge(p, dir or "back") then
        say("dodge " .. (dir or "back"))
    else
        say("dodge refused (aim held? cooldown?)")
    end
end

-- Watches the aim: projectile point against the game's aim vector, twice a second.
function SFDevKit.aimWatch(seconds)
    local p = getSpecificPlayer(0)
    local untilMs = getTimestampMs() + (tonumber(seconds) or 15) * 1000
    local nextMs = 0
    local function tick()
        local now = getTimestampMs()
        if now > untilMs then
            Events.OnTick.Remove(tick)
            return say("aimWatch done")
        end
        if now < nextMs or not p:isAiming() then return end
        nextMs = now + 500
        local at = SF.abilityAimPoint(p, 12)
        local ox, oy = p:getX(), p:getY()
        if p.getAimOriginPosX then ox, oy = p:getAimOriginPosX(), p:getAimOriginPosY() end
        local dx, dy = at.x - ox, at.y - oy
        local v = p:getAimVector(Vector2.new())
        local mine = math.atan2(dy, dx)
        local game = math.atan2(v:getY(), v:getX())
        local off = math.abs(math.deg((mine - game + math.pi) % (2 * math.pi) - math.pi))
        say(string.format("aim point %.2f, %.2f (%.1f tiles, height %.2f)%s: %.1f degrees off the game's aim",
            at.x, at.y, math.sqrt(dx * dx + dy * dy), SF.aimHeight(p),
            at.target and (" on " .. tostring(SF.npcKind and SF.npcKind(at.target) or "a character")) or "", off))
    end
    Events.OnTick.Add(tick)
    say("aimWatch: hold the aim and move the cursor")
end

-- NPCs for testing ---------------------------------------------------------------------------------------------------

local function nearestNpc(p, radius)
    local best, bestD = nil, radius
    if not SF.forEachNpc then return nil end
    SF.forEachNpc(function(o)
        local d = o:DistTo(p)
        if not o:isDead() and d <= bestD then best, bestD = o, d end
    end)
    return best
end
SFDevKit.nearestNpc = nearestNpc

function SFDevKit.npcAbilities(radius)
    local SFNA = require "StyleFramework/SF_NpcAbilities"
    local p = getSpecificPlayer(0)
    if not p then return end
    local count = 0
    SFNA.forEachNpc(function(npc, kind)
        if npc:DistTo(p) <= (radius or 25) then
            count = count + 1
            local list = SFNA.getNpcAbilities(npc)
            say(string.format("npc %s (%s): %s", tostring(SFNA.npcId(npc)), tostring(kind),
                #list > 0 and table.concat(list, ", ") or "none"))
        end
    end)
    if count == 0 then say("no NPCs within " .. tostring(radius or 25) .. " tiles") end
end

function SFDevKit.npcCast(abilityId, heavy)
    local SFNA = require "StyleFramework/SF_NpcAbilities"
    local p = getSpecificPlayer(0)
    local npc = p and nearestNpc(p, 20)
    if not npc then say("no NPC within 20 tiles") return false end
    local target = SFNA.npcTarget(npc, 14, true) or p
    local ok, why = SFNA.npcUseAbility(npc, abilityId, target, {}, heavy == true)
    say("npcCast " .. tostring(abilityId) .. ": " .. (ok and "ok" or tostring(why)))
    return ok
end

function SFDevKit.factions(modId)
    local SFNF = require "StyleFramework/SF_NpcFactions"
    if SFNF.openNpcFactionsUI then
        return SFNF.openNpcFactionsUI(getSpecificPlayer(0), modId)
    end
    say("SF_NpcFactionsUI not loaded")
    return nil
end

function SFDevKit.spawnNpc()
    local S = ProjectALife and ProjectALife.DebugService
    if type(S) ~= "table" or type(S.rawSpawn) ~= "function" then return nil, "A-Life's DebugService isn't loaded" end
    local p = getSpecificPlayer(0)
    local ok, ids = pcall(S.hostileProfileIds, 1, getTimestampMs(), nil, true, nil, 1)
    local profile = ok and type(ids) == "table" and ids[1] or nil
    if not profile then return nil, "no A-Life profile to spawn" end
    local r = S.rawSpawn(p, { profileIds = { profile }, count = 1, x = math.floor(p:getX() + 3),
        y = math.floor(p:getY()), z = math.floor(p:getZ()), mode = "idle", radius = 1,
        playerStance = "friendly", explicit = true, requestId = "sfdevkit-" .. getTimestampMs() }, true)
    if type(r) ~= "table" or not r.ok then
        return nil, "A-Life refused: " .. tostring(type(r) == "table" and r.reason or r)
    end
    say("neutral A-Life NPC on its way (" .. tostring(profile) .. ")")
    return r
end

-- One NPC of every loaded NPC mod, for the tests that want a kind (Awakened's bolt and Mend on each mod's NPCs).
-- Each spawner returns true once asked, or nil, why. All spawn a few tiles east of you, friendly where the mod has
-- such a thing: A-Life's "friendly" stance, a Bandits companion, a Knoxbound survivor (a follower), an Echoes of
-- Humanity civilian.
SFDevKit.KIND_RANGE = 7
local EOH_DEF = "styleframework.dev.civilian"
local eohDefined = false

local function spotEast(dx)
    local p = getSpecificPlayer(0)
    return p, math.floor(p:getX() + dx), math.floor(p:getY()), math.floor(p:getZ())
end

local spawners = {}
spawners.alife = function()
    return SFDevKit.spawnNpc()
end
spawners.bandits = function()
    if type(BanditCustom) ~= "table" or type(BanditCustom.ClanGetAllSorted) ~= "function" then
        return nil, "Bandits isn't loaded"
    end
    pcall(BanditCustom.Load)
    local cid = nil
    for id in pairs(BanditCustom.ClanGetAllSorted() or {}) do cid = cid or id end
    if not cid then return nil, "Bandits has no clan to spawn from" end
    local p, x, y, z = spotEast(3)
    local args = { cid = cid, x = x, y = y + 1, z = z, program = "Companion", size = 1 }
    -- Single player runs the server's Lua too: call its spawner straight (the menu sends it as a client command).
    local server = BanditServer and BanditServer.Spawner and BanditServer.Spawner.Clan
    if type(server) == "function" then server(p, args) else sendClientCommand(p, "Spawner", "Clan", args) end
    return true
end
spawners.knoxbound = function()
    local director = Knoxbound and Knoxbound.Director
    if type(director) ~= "table" or type(director.spawn) ~= "function" then
        return nil, "Knoxbound Survivors isn't loaded"
    end
    local _, x, y, z = spotEast(3)
    local square = getCell():getGridSquare(x, y - 1, z)
    if not square then return nil, "no square to spawn on" end
    local npc = director:spawn(square, nil)
    if not npc then return nil, "Knoxbound refused (its survivor limit, or no free square)" end
    return true
end
spawners.echoes = function()
    local api = EchoesOfHumanity and EchoesOfHumanity.NPC
    if type(api) ~= "table" or type(api.spawnDefinition) ~= "function" then
        return nil, "Echoes of Humanity isn't loaded"
    end
    if not eohDefined then
        local r = api.registerDefinition({ id = EOH_DEF, displayName = "Test Civilian", role = "CIVILIAN" })
        local reason = type(r) ~= "boolean" and r and r.reason or nil
        if not (r and (r == true or r.accepted or reason == "duplicate_definition_id")) then
            return nil, "Echoes of Humanity refused the definition: " .. tostring(reason)
        end
        eohDefined = true
    end
    local _, x, y, z = spotEast(4)
    local r = api.spawnDefinition({ definitionId = EOH_DEF, x = x, y = y, z = z, displayName = "Test Civilian" })
    if not (r and r.accepted) then return nil, "Echoes of Humanity refused: " .. tostring(r and r.reason) end
    return true
end
SFDevKit.spawners = spawners

-- The nearest NPC of kind ("alife", "bandits", "echoes", "knoxbound") within radius of the player.
function SFDevKit.nearestOfKind(kind, radius)
    local p, best, bestD = getSpecificPlayer(0), nil, radius
    if not (p and SF.forEachNpc and SF.npcKind) then return nil end
    SF.forEachNpc(function(o)
        local d = o:DistTo(p)
        if not o:isDead() and d <= bestD and SF.npcKind(o) == kind then best, bestD = o, d end
    end)
    return best
end

-- Spawns one NPC of kind; nil, why when its mod isn't loaded or refuses.
function SFDevKit.spawnKind(kind)
    local spawn = spawners[kind]
    if not spawn then return nil, "no spawner for " .. tostring(kind) end
    local ok, r, why = pcall(spawn)
    if not ok then return nil, "spawner failed: " .. tostring(r) end
    if r then print("[SFDevKit] npc_spawn kind=" .. kind) end
    return r, why
end

-- Every mod's tests in one go -------------------------------------------------------------------------------------

SFDevRuns = SFDevRuns or {}
SFDevKit.NPC_WAIT_MS = 20000 -- A-Life's spawn takes 8 s or more to arrive
local all = nil

local function allLog(line)
    print("[SFDevKit] testAll: " .. line)
    if all then all.lines[#all.lines + 1] = line end
end

local SUMMARY_FILE = "AllTests.log"

local function openDevWriter(name, append)
    if getModStorage then
        local okS, storage = pcall(getModStorage)
        if okS and storage then
            local fn = append and storage.appender or storage.writer
            local okW, w = pcall(fn, storage, name)
            if okW and w then return w, "Zomboid/mod_storage/StyleFramework/" .. name end
        end
    end
    local ok, w = pcall(getFileWriter, name, true, append and true or false)
    return ok and w or nil, "Zomboid/Lua/" .. name
end

-- The summary where it can't be missed: a file, and a dialog that stays until it's closed.
local function showSummary(lines, failed)
    local writer, logPath = openDevWriter(SUMMARY_FILE, false)
    if writer then
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        writer:close()
    end
    if ISModalDialog and getCore then
        local text = (failed and "Tests: some failed" or "Tests: all passed") .. "\n\n" .. table.concat(lines, "\n")
            .. "\n\nLog: " .. logPath
        pcall(function()
            local w, h = 520, 110 + 20 * #lines
            local modal = ISModalDialog:new(getCore():getScreenWidth() / 2 - w / 2,
                getCore():getScreenHeight() / 2 - h / 2, w, h, text, false, nil, nil, nil)
            modal:initialise()
            modal:addToUIManager()
        end)
    end
end

local function allFinish()
    local total = { PASS = 0, FAIL = 0, SKIP = 0 }
    for _, run in ipairs(all.runs) do
        local c = run.result or {}
        for k in pairs(total) do total[k] = total[k] + (c[k] or 0) end
        allLog(string.format("%s: %d passed, %d failed, %d skipped", run.name, c.PASS or 0, c.FAIL or 0, c.SKIP or 0))
        if type(run.after) == "function" then
            local ok, err = pcall(run.after)
            if not ok then allLog(run.name .. " setup failed: " .. tostring(err)) end
        end
    end
    local summary = string.format("all: %d passed, %d failed, %d skipped", total.PASS, total.FAIL, total.SKIP)
    allLog(summary)
    allLog("ready to test by hand: see each mod's setup lines above")
    local p = getSpecificPlayer(0)
    if p and HaloTextHelper then
        pcall(total.FAIL > 0 and HaloTextHelper.addBadText or HaloTextHelper.addGoodText, p, "Tests " .. summary)
    end
    SFDevKit.lastAll = { total = total, lines = all.lines }
    local brief = {}
    for _, line in ipairs(all.lines) do
        if line:find("passed") then brief[#brief + 1] = line end
    end
    showSummary(brief, total.FAIL > 0)
    all = nil
end

-- Before each run: an NPC of every loaded NPC mod within KIND_RANGE tiles (the last run's may have been pushed off,
-- frozen away or killed), spawning those missing and waiting up to NPC_WAIT_MS for them. A mod that isn't loaded
-- or refuses is left out (its tests skip); all.wanted is the kinds still awaited. Each kind counts once it has been
-- seen near: they arrive at their own pace (A-Life's in 8 s or more) and wander, so waiting for all at once can fail.
local function kindsMissing()
    local missing = {}
    for kind in pairs(all.wanted or {}) do
        if SFDevKit.nearestOfKind(kind, SFDevKit.KIND_RANGE) then
            all.wanted[kind] = nil
            allLog(kind .. " NPC near")
        else
            missing[#missing + 1] = kind
        end
    end
    table.sort(missing)
    return missing
end

-- Where the nearest NPC of kind is now, for the log: "12.3 tiles" or "none in the cell".
local function whereIs(kind)
    local npc = SFDevKit.nearestOfKind(kind, 300)
    local p = getSpecificPlayer(0)
    return npc and p and string.format("nearest %.1f tiles", npc:DistTo(p)) or "none found"
end
local function wantNpc(now)
    all.phase, all.npcDeadline, all.wanted = "npc", now + SFDevKit.NPC_WAIT_MS, {}
    local kinds = {}
    for kind in pairs(spawners) do kinds[#kinds + 1] = kind end
    table.sort(kinds)
    for _, kind in ipairs(kinds) do
        if not SFDevKit.nearestOfKind(kind, SFDevKit.KIND_RANGE) then
            local r, why = SFDevKit.spawnKind(kind)
            if r then
                all.wanted[kind] = true
            elseif not all.told[kind] then
                all.told[kind] = true
                allLog("no " .. kind .. " NPC spawned (" .. tostring(why) .. ")")
            end
        end
    end
    local any = false
    for _ in pairs(all.wanted) do any = true end
    if not any then all.npcDeadline = 0 end
end

local function allTick()
    if not all then return end
    local now = getTimestampMs()
    if all.phase == "npc" then
        local missing = kindsMissing()
        if #missing == 0 or now >= all.npcDeadline then
            for _, kind in ipairs(missing) do
                allLog(kind .. " NPC not near after " .. (SFDevKit.NPC_WAIT_MS / 1000) .. " s (" .. whereIs(kind)
                    .. "): its NPC tests will skip")
            end
            allLog(nearestNpc(getSpecificPlayer(0), 8) and "an NPC is near" or "no NPC near: the NPC tests will skip")
            local run = all.runs[all.index]
            all.phase = "runs"
            allLog("starting " .. run.name)
            local ok, err = pcall(run.start)
            if ok then run.started = true else allLog(run.name .. " didn't start: " .. tostring(err)) end
        end
        return
    end
    local run = all.runs[all.index]
    if run and run.started and run.busy() then return end
    if run and run.started then run.result = run.counts() end
    all.index = all.index + 1
    if not all.runs[all.index] then return allFinish() end
    wantNpc(now)
end

function SFDevKit.testAll()
    if all then return say("testAll: already running") end
    if isClient() or isServer() then return say("testAll: single player only") end
    local p = getSpecificPlayer(0)
    if not p then return say("testAll: load into a game first") end
    all = { runs = {}, lines = {}, phase = "runs", index = 0, told = {} }
    for name, def in pairs(SFDevRuns) do
        all.runs[#all.runs + 1] = { name = name, order = def.order or 50, start = def.start, busy = def.busy,
            counts = def.counts, after = def.after }
    end
    table.sort(all.runs, function(a, b) return a.order < b.order end)
    if #all.runs == 0 then all = nil return say("testAll: no mod has joined (SFDevRuns is empty)") end
    local names = {}
    for _, run in ipairs(all.runs) do names[#names + 1] = run.name end
    allLog("runs: " .. table.concat(names, ", "))
end

Events.OnTick.Add(allTick)

-- Death report -------------------------------------------------------------------------------------------------------

local DEATH_FILE = "DeathReport.log"
SFDevKit.DAMAGE_KEEP = 25
local damages = {} -- the last DAMAGE_KEEP of the local player's damage: { ms, type, amount, health }

local function noteDamage(character, damageType, damage)
    if not (character and character.isLocalPlayer and character:isLocalPlayer()) then return end
    local health = 0
    pcall(function() health = character:getBodyDamage():getOverallBodyHealth() end)
    damages[#damages + 1] = { ms = getTimestampMs(), type = tostring(damageType), amount = tonumber(damage) or 0,
        health = health }
    if #damages > SFDevKit.DAMAGE_KEEP then table.remove(damages, 1) end
end

local function describe(c)
    local kind = SF.npcKind and SF.npcKind(c) or nil
    if instanceof(c, "IsoZombie") and not kind then return "zombie" end
    if instanceof(c, "IsoPlayer") and not kind then return "player" end
    return tostring(kind or "character")
end

function SFDevKit.deathReport(victim)
    local lines, now = {}, getTimestampMs()
    local function add(s) lines[#lines + 1] = s say("death: " .. s) end
    local okDate, stamp = pcall(os.date, "%Y-%m-%d %H:%M:%S")
    add("---- " .. (okDate and stamp or "") .. " " .. tostring(victim:getUsername()))
    add("last damage (newest last):")
    for _, d in ipairs(damages) do
        add(string.format("  %.1f s before: %s %.2f (health then %.1f)", (now - d.ms) / 1000, d.type, d.amount,
            d.health))
    end
    local body = victim:getBodyDamage()
    add(string.format("health %.1f, infected %s", body:getOverallBodyHealth(), tostring(body:IsInfected())))
    local parts = body:getBodyParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part:getHealth() < 100 or part:bleeding() or part:getBurnTime() > 0 then
            add(string.format("  %s: health %.0f bleeding %s burn %.1f", tostring(part:getType()), part:getHealth(),
                tostring(part:bleeding()), part:getBurnTime()))
        end
    end
    local stats = victim:getStats()
    for _, name in ipairs({ "FOOD_SICKNESS", "SICKNESS", "POISON", "TEMPERATURE", "ENDURANCE", "PANIC" }) do
        local stat = CharacterStat[name]
        if stat then add(string.format("  %s %.2f", name, stats:get(stat))) end
    end
    add("on fire: " .. tostring(victim:isOnFire()))
    local by = victim:getAttackedBy()
    add("attacked by: " .. (by and (describe(by) .. string.format(" %.1f tiles", by:DistTo(victim))) or "-"))
    add("within 15 tiles:")
    local cell, px, py, pz = getCell(), victim:getX(), victim:getY(), math.floor(victim:getZ())
    for sx = math.floor(px) - 15, math.floor(px) + 15 do
        for sy = math.floor(py) - 15, math.floor(py) + 15 do
            local square = cell:getGridSquare(sx, sy, pz)
            local list = square and square:getMovingObjects()
            for i = 0, (list and list:size() or 0) - 1 do
                local o = list:get(i)
                if o ~= victim and instanceof(o, "IsoGameCharacter") and not o:isDead() then
                    local held = o:getPrimaryHandItem()
                    add(string.format("  %s %.1f tiles, holding %s", describe(o), o:DistTo(victim),
                        held and held:getFullType() or "-"))
                end
            end
        end
    end
    local writer = openDevWriter(DEATH_FILE, true)
    if writer then
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        writer:close()
    end
    return lines
end

if Events.OnPlayerGetDamage then Events.OnPlayerGetDamage.Add(noteDamage) end
Events.OnPlayerDeath.Add(function(deadPlayer)
    if deadPlayer and deadPlayer:isLocalPlayer() then pcall(SFDevKit.deathReport, deadPlayer) end
end)
