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
--   SFDevKit.grantProgression(trackId, amount)  add points on a track to you, e.g. ("awakened_arcane", 25)
--   SFDevKit.progression()       the Styles page's progress view (tracks and enhancements)
--   SFDevKit.attacks()           the attacking style, the next move, heavy mode, endurance and fatigue
--   SFDevKit.npcAdapter(name, on)  switch an NPC mod's adapter (echoes, alife, bandits) off (false) or on: its
--                                patches call the mod straight through, to tell its bugs from ours
--   SFDevKit.spark()             the dev ability, Dev: Spark (Abilities tab, "Dev kit" group): a projectile that
--                                says where it landed, costing 1% endurance and 1 dev charge (5, refilled here),
--                                2 s cooldown. Put it in a slot and press the slot's key, with the aim held and not.
--   SFDevKit.aimWatch(seconds)   for that long (default 15), each half second while you hold the aim: where a
--                                projectile would go (SF.abilityAimPoint), and how many degrees its way is off the
--                                game's own aim (getAimVector). A few degrees at most when it matches the reticle.
--   SFDevKit.edges(radius)       every wall-like edge within radius tiles (default 3) of you, on your floor: its
--                                objects' tile names and the flags that decide whether a bolt passes (Hoppable,
--                                TallHoppable, Wall, collide, IsLow, halfheight, the object's class), and Style
--                                Framework's verdict (SF.edgeBlocks: blocks or passes, low or not). Stand by an edge
--                                a bolt wrongly stops at (or passes) and send the lines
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
--   SFDevKit.buildable(entity, sprites)  why a buildable (its entity script's name, e.g. "AWK_ArcaneCircle") does
--                                or doesn't show in the Build menu: each sprite found and textured, the build object
--                                the game made of its SpriteConfig, and its recipe. Returns ok, problems
--   SFDevKit.traceBuild(on)      logs each step after the Build menu's Build is clicked: the build object the panel
--                                picks, the cursor made and handed to the game, and the first draws of it (its face,
--                                where), with any error. SFDevKit.traceBuild(false) stops it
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

function SFDevKit.buildable(entity, sprites)
    local problems = {}
    for _, name in ipairs(sprites or {}) do
        local sprite = getSprite(name)
        if not sprite then
            problems[#problems + 1] = "no sprite " .. name .. " (its .tiles isn't loaded, or names it otherwise)"
        elseif not sprite:getTexture() then
            problems[#problems + 1] = "sprite " .. name .. " has no texture (its .pack isn't loaded)"
        end
    end
    local info
    local infos = SpriteConfigManager.GetObjectInfoList()
    for i = 0, infos:size() - 1 do
        local candidate = infos:get(i)
        local script = candidate:getScript()
        local name = script and script:getName() or ""
        if name == entity or name:sub(-#entity - 1) == "." .. entity then info = candidate end
    end
    if not info then
        problems[#problems + 1] = "the game made no build object of " .. entity .. "'s SpriteConfig"
    elseif not info:getRecipe() then
        problems[#problems + 1] = entity .. " has no CraftRecipe the Build menu can use"
    end
    for _, line in ipairs(problems) do print("[SFDevKit] buildable " .. entity .. ": " .. line) end
    print("[SFDevKit] buildable " .. entity .. ": " .. (#problems == 0 and "ok" or (#problems .. " problem(s)")))
    return #problems == 0, problems
end

local buildTrace = {}

local function traceLine(text)
    print("[SFDevKit] build_trace " .. text)
end

-- Wraps tbl[key] with a logging version (once); SFDevKit.traceBuild(false) puts the original back.
local function wrap(tbl, key, name, around)
    if not tbl or type(tbl[key]) ~= "function" or buildTrace[name] then
        traceLine(name .. " not wrapped (" .. (tbl and type(tbl[key]) or "no table") .. ")")
        return
    end
    local original = tbl[key]
    buildTrace[name] = { tbl = tbl, key = key, original = original }
    tbl[key] = function(...)
        return around(original, ...)
    end
end

function SFDevKit.traceBuild(on)
    if on == false then
        for name, w in pairs(buildTrace) do
            w.tbl[w.key] = w.original
            buildTrace[name] = nil
        end
        traceLine("off")
        return
    end
    local draws = 0
    wrap(ISBuildPanel, "createBuildIsoEntity", "panel", function(original, self, dontSetDrag)
        local info = self.logic and self.logic:getSelectedBuildObject()
        local recipe = self.logic and self.logic:getRecipe()
        traceLine("panel.createBuildIsoEntity dontSetDrag=" .. tostring(dontSetDrag) .. " recipe="
            .. tostring(recipe and recipe:getName()) .. " info=" .. tostring(info and info:getName()))
        local ok, err = pcall(original, self, dontSetDrag)
        traceLine("panel.createBuildIsoEntity ok=" .. tostring(ok) .. " err=" .. tostring(err) .. " cursor="
            .. tostring(self.buildEntity ~= nil) .. " blockBuild=" .. tostring(self.buildEntity
            and self.buildEntity.blockBuild) .. " drag=" .. tostring(getCell():getDrag(self.player:getPlayerNum())
            == self.buildEntity))
        draws = 0
    end)
    wrap(ISBuildIsoEntity, "render", "render", function(original, self, x, y, z, square)
        local ok, err = pcall(original, self, x, y, z, square)
        draws = draws + 1
        if draws <= 3 or not ok then
            local face = self.face
            traceLine("cursor.render " .. tostring(self.name) .. " at " .. tostring(x) .. "," .. tostring(y) .. ","
                .. tostring(z) .. " ok=" .. tostring(ok) .. " err=" .. tostring(err) .. " face=" .. tostring(face
                and (face:getWidth() .. "x" .. face:getHeight())) .. " nSprite=" .. tostring(self.nSprite))
        end
    end)
    traceLine("on: open the Build menu, pick the buildable, click Build, move the mouse over the ground")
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
    items = { "Base.Katana" }, abilities = { sf_dev_spark = 1 } }
SF.registerEnhancement{ id = SFDevKit.ENHANCEMENT, name = "Dev: Keen edge", target = SFDevKit.TRACK,
    description = "Dev: Spark is ready again in half the time.", stats = { cooldown = -50 } }

-- Opens the Styles page on its progress view (what its Tracks and enhancements button does).
function SFDevKit.progression()
    if SFDevKit.styles then SFDevKit.styles() end
    local w = getPlayerInfoPanel and getPlayerInfoPanel(0)
    if w and w.sfStylePage then w.sfStylePage:openProgression() end
end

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
    description = "A technique: your swings play its moves; each hit is counted.",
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
function SFDevKit.edges(radius)
    require "StyleFramework/SF_Environment"
    local p = getSpecificPlayer(0)
    local r = tonumber(radius) or 3
    local cx, cy, z = math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ())
    local cell = getCell()
    local function flags(obj, north)
        local props = obj:getProperties()
        local side = north and "N" or "W"
        local out = {}
        for _, name in ipairs({ "Hoppable", "TallHoppable", "Wall", "collide", "door", "window" }) do
            local ok, has = pcall(function() return props:has(IsoFlagType[name .. side]) end)
            if ok and has then out[#out + 1] = name .. side end
        end
        for _, name in ipairs({ "halfheight", "WallNW", "WallSE" }) do
            local ok, has = pcall(function() return props:has(IsoFlagType[name]) end)
            if ok and has then out[#out + 1] = name end
        end
        for _, name in ipairs({ "IsLow", "WallType", "RoofWallStart", "CustomName", "GroupName" }) do
            local ok, value = pcall(function() return props:has(name) and props:get(name) end)
            if ok and value then out[#out + 1] = name .. "=" .. tostring(value) end
        end
        return table.concat(out, ",")
    end
    local shown = 0
    for x = cx - r, cx + r do
        for y = cy - r, cy + r do
            local sq = cell:getGridSquare(x, y, z)
            for _, edge in ipairs({ { 0, -1, true, "north" }, { -1, 0, false, "west" } }) do
                local other = sq and cell:getGridSquare(x + edge[1], y + edge[2], z)
                if sq and other then
                    local parts = {}
                    local objects = sq:getObjects()
                    for i = 0, objects:size() - 1 do
                        local obj = objects:get(i)
                        local f = flags(obj, edge[3])
                        if f ~= "" then
                            local sprite = obj:getSprite() and obj:getSprite():getName() or "?"
                            local class = tostring(obj:getClass()):match("[%w_]+$") or "?"
                            parts[#parts + 1] = sprite .. " (" .. class .. ": " .. f .. ")"
                        end
                    end
                    local blocked = other:isBlockedTo(sq)
                    if #parts > 0 or blocked then
                        shown = shown + 1
                        local dx, dy = -edge[1], -edge[2] -- from the neighbour into this square
                        say(string.format("edge %s of %d,%d,%d (you +%d,+%d): game %s; bolt %s, low %s; %s",
                            edge[4], x, y, z, x - cx, y - cy, blocked and "blocked" or "open",
                            SF.edgeBlocks(other, sq, dx, dy) and "STOPS" or "passes",
                            tostring(SF.lowEdge(other, sq, dx, dy)), table.concat(parts, "; ")))
                    end
                end
            end
        end
    end
    say(string.format("edges: %d within %d tiles of %d,%d,%d", shown, r, cx, cy, z))
end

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
