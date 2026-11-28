-- Block abilities: what a raised guard does. A block ability is an ability (SF.registerAbility) of class "block",
-- used only through the Guard key (SF_Guard.lua): it never shows in the Abilities window, the Abilities tab or a
-- mod's book, never goes in a slot, and SF.useAbility refuses it. Each player picks one for the guard; while their
-- guard is up, that ability decides what happens to the hits that reach them (one hit guard, "sf_block", asks it).
--
--   local SF = require "StyleFramework/SF_Block"
--
--   SF.registerAbility{
--       id = "mymod_parry", class = "block",
--       group = "UI_MyMod_Group", name = "UI_MyMod_Parry", description = "UI_MyMod_Parry_Desc",
--       learn = "MyMod_Parry",          -- or known = function(character) ... end, as any ability
--       fits = function(character, item) return true end, -- optional: the held items it works with (the main
--                                       -- hand's, else the off hand's; nil for empty hands). Without it, any
--       auto = 10,                      -- optional: taken without a pick, for an item it fits; the highest auto
--                                       -- wins. Without it the ability is used only when picked
--       block = function(hit, defender, ability) return true end, -- optional: a hit reaching the raised guard
--                                       -- (SF_Combat.lua's hit, and its answers: true stops it, a number 0-1 is
--                                       -- the share soaked, nil has no say). Runs where the hit is settled
--       raise = function(character, ability) end, -- optional: the guard went up with it, on the player's client
--       lower = function(character, ability) end, -- optional: the guard came down
--       -- optional, for one that raises something through its effect (a shield): aim, range, cost, cooldown,
--       -- server, show as for any ability, used with SF.useGuardAbility(character, id) from raise
--   }
--
--   SF.setGuardAbility(character, id)   the player's pick for the guard (nil clears it); must be a known block
--                                       ability. Saved in their modData. Returns whether it took
--   SF.getGuardAbilityId(character)     the pick, whether or not it's usable now
--   SF.knownBlockAbilities(character)   the block abilities the character knows, in registration order
--   SF.guardAbilityFor(character, item) the block ability the guard uses with item: the pick when it's known and
--                                       fits the item; else the known one with the highest auto that fits it
--                                       (earliest registered on a tie); else nil (the guard only poses)
--   SF.getActiveGuardAbility(character) for a local player, guardAbilityFor their held item; for anyone else (the
--                                       server, another client), the one the relay last named, if it's known and
--                                       fits what they hold there
--   SF.useGuardAbility(character, id)   from a block ability's raise: uses its effect as SF.useAbility uses a slot
--                                       ability's (cost, cooldown, the server's word)
--   SF.guardFaces(defender, attacker, arc)  whether attacker is within arc (a cosine: 0.25 is about 75 degrees
--                                       either side) of where defender faces
--
-- The framework's own block ability, "sf_block" (auto 0, any melee weapon): with the guard up, a melee hit from in
-- front is blocked at a chance between the sandbox's BlockChanceMin and BlockChanceMax by the player's skill with
-- the held weapon (SF.getItemSkillLevel), for BlockEndurance percent endurance (none left: no block). A blocked
-- hit deals nothing, a zombie attacker staggers back, and everyone sees "Blocked" and hears the clang (the
-- "sf:block" effect). So every melee weapon has an answer; a mod's own (Photon Sword's) takes over with a higher
-- auto for its items.
--
-- The relay sends each player's active block ability with their style state (guardAbility), so the server and other
-- clients judge hits on them with it. Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_Guard"
require "StyleFramework/SF_Combat"
require "StyleFramework/SF_Layers" -- SF.getItemSkillLevel

local Block = {}
SF._Block = Block

SF.BLOCK_ARC = 0.25
Block.DEFAULT_ID = "sf_block"
Block.EFFECT = "sf:block"
Block.SOUND = "ArmourMeleeHitMetal"
Block.DEFAULTS = { BlockChanceMin = 20, BlockChanceMax = 70, BlockEndurance = 3 }

local relayed = setmetatable({}, { __mode = "k" }) -- remote character -> block ability id the relay named
local raised = {}                                  -- local player num -> the ability their guard raised
local reported = {}

local log = SF._Abilities.log

local function report(id, err)
    if reported[id] then
        return
    end
    reported[id] = true
    log("block_ability_failed", { ability = id, error = err })
end

-- A sandbox option of Style Framework's, or its default.
function Block.setting(name)
    local page = SandboxVars and SandboxVars.StyleFramework
    local value = page and tonumber(page[name])
    if value == nil then
        return Block.DEFAULTS[name]
    end
    return value
end

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

-- The item the guard is raised with: the main hand's, else the off hand's (nil with empty hands).
function SF.guardItem(character)
    return character:getPrimaryHandItem() or character:getSecondaryHandItem()
end

function Block.isMelee(item)
    return item ~= nil and instanceof(item, "HandWeapon") and not item:isRanged()
end

local function guardData(character)
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    return md.SFAbilities
end

function SF.getGuardAbilityId(character)
    return character and guardData(character).guard or nil
end

function SF.setGuardAbility(character, id)
    if not character then
        return false
    end
    if id ~= nil and (not SF.isBlockAbility(id) or not SF.knowsAbility(character, id)) then
        return false
    end
    guardData(character).guard = id
    log("guard_ability_picked", { ability = tostring(id) })
    return true
end

function SF.knownBlockAbilities(character)
    local out = {}
    for _, ability in ipairs(SF.getBlockAbilities()) do
        if SF.knowsAbility(character, ability.id) then
            out[#out + 1] = ability
        end
    end
    return out
end

local function fits(ability, character, item)
    if ability.fits == nil then
        return true
    end
    local ok, result = pcall(ability.fits, character, item)
    if not ok then
        report(ability.id, result)
        return false
    end
    return result == true
end
Block.fits = fits

function SF.guardAbilityFor(character, item)
    if not character then
        return nil
    end
    local pick = SF.getAbility(SF.getGuardAbilityId(character) or "")
    if pick and SF.isBlockAbility(pick) and SF.knowsAbility(character, pick.id) and fits(pick, character, item) then
        return pick
    end
    local best = nil
    for _, ability in ipairs(SF.knownBlockAbilities(character)) do
        local auto = tonumber(ability.auto)
        if auto and (best == nil or auto > tonumber(best.auto)) and fits(ability, character, item) then
            best = ability
        end
    end
    return best
end

function SF.getActiveGuardAbility(character)
    if not character then
        return nil
    end
    if isLocal(character) then
        return SF.guardAbilityFor(character, SF.guardItem(character))
    end
    local ability = SF.getAbility(relayed[character] or "")
    if ability and SF.isBlockAbility(ability) and SF.knowsAbility(character, ability.id)
            and fits(ability, character, SF.guardItem(character)) then
        return ability
    end
    return nil
end

-- The id the relay sends for a local player ("" with none).
function SF.getActiveGuardAbilityId(character)
    local ability = SF.getActiveGuardAbility(character)
    return ability and ability.id or ""
end

-- The relay's side: what a remote player's guard uses (SF_Relay.lua's apply).
function SF._setRelayedGuardAbility(character, id)
    if character then
        relayed[character] = id ~= "" and id or nil
    end
end

function SF.useGuardAbility(character, id)
    return SF._Abilities.use(character, id, true)
end

function SF.guardFaces(defender, attacker, arc)
    if not defender or not attacker or defender == attacker then
        return false
    end
    local f = defender:getForwardDirection()
    local dx, dy = attacker:getX() - defender:getX(), attacker:getY() - defender:getY()
    local d = math.sqrt(dx * dx + dy * dy)
    return d >= 0.01 and (dx * f:getX() + dy * f:getY()) / d >= (arc or SF.BLOCK_ARC)
end

-- The hit guard: a hit reaching a real player whose guard is up goes to their active block ability.
function Block.guardHit(hit)
    local target = hit.target
    if not target or not SF.isRealPlayer(target) or not SF.isGuarding(target) then
        return nil
    end
    if target.isOnFloor and target:isOnFloor() then
        return nil
    end
    local ability = SF.getActiveGuardAbility(target)
    if not ability or type(ability.block) ~= "function" then
        return nil
    end
    local ok, result = pcall(ability.block, hit, target, ability)
    if not ok then
        report(ability.id, result)
        return nil
    end
    return result
end
SF.addHitGuard("sf_block", Block.guardHit)

-- Raising and lowering, on the player's client.
function Block.onGuardChanged(character, on)
    local num = character:getPlayerNum()
    if on then
        local ability = SF.getActiveGuardAbility(character)
        raised[num] = ability
        log("guard_ability_raised", { ability = ability and ability.id or "none" })
        if ability and type(ability.raise) == "function" then
            local ok, err = pcall(ability.raise, character, ability)
            if not ok then
                report(ability.id, err)
            end
        end
        return
    end
    local ability = raised[num]
    raised[num] = nil
    if ability and type(ability.lower) == "function" then
        local ok, err = pcall(ability.lower, character, ability)
        if not ok then
            report(ability.id, err)
        end
    end
end
SF.onGuardChanged(Block.onGuardChanged)

-- The framework's block ------------------------------------------------------------------------------------------

-- What a block costs: endurance, kept on the player's client. In single player and on that client it's taken here;
-- the server (judging a hit there) tells the client to take it.
function Block.spendEndurance(defender, amount)
    if amount <= 0 then
        return
    end
    if isServer() then
        sendServerCommand(defender, "StyleFramework", "blockCost", { id = defender:getOnlineID(), amount = amount })
        return
    end
    defender:getStats():remove(CharacterStat.ENDURANCE, amount)
end

function Block.chance(defender, item)
    local low, high = Block.setting("BlockChanceMin"), Block.setting("BlockChanceMax")
    low, high = math.min(low, high), math.max(low, high)
    local level = SF.getItemSkillLevel and tonumber(SF.getItemSkillLevel(defender, item)) or 0
    return low + (high - low) * math.min(math.max(level, 0), 10) / 10
end

function Block.defaultBlock(hit, defender)
    local attacker, weapon = hit.attacker, hit.weapon
    if hit.ranged or not attacker or not Block.isMelee(weapon) then
        return nil
    end
    local item = SF.guardItem(defender)
    if not Block.isMelee(item) or not SF.guardFaces(defender, attacker, SF.BLOCK_ARC) then
        return nil
    end
    local cost = math.max(Block.setting("BlockEndurance"), 0) / 100
    local have = tonumber(defender:getStats():get(CharacterStat.ENDURANCE)) or 0
    if have < cost then
        log("block_too_tired", { endurance = string.format("%.2f", have) })
        return nil
    end
    local chance = Block.chance(defender, item)
    if ZombRand(100) >= chance then
        return nil
    end
    Block.spendEndurance(defender, cost)
    if hit.authority and instanceof(attacker, "IsoZombie") then
        pcall(function() attacker:setStaggerBack(true) end)
    end
    log("block", { ability = Block.DEFAULT_ID, chance = math.floor(chance), cost = cost })
    pcall(SF.runEffect, defender, Block.EFFECT, attacker, {})
    return true
end

SF.registerEffect(Block.EFFECT, {
    range = 4,
    show = function(caster, target, point, data)
        if not caster then
            return
        end
        pcall(function() caster:getEmitter():playSound(Block.SOUND) end)
        if isLocal(caster) and HaloTextHelper then
            HaloTextHelper.addGoodText(caster, getText("UI_SF_Blocked"))
        end
    end,
})

SF.registerAbility({
    id = Block.DEFAULT_ID,
    class = "block",
    group = "UI_SF_Abilities_Guard",
    name = "UI_SF_Block_Name",
    description = "UI_SF_Block_Desc",
    colour = { 0.75, 0.75, 0.8 },
    known = function() return true end,
    auto = 0,
    fits = function(character, item) return Block.isMelee(item) end,
    block = Block.defaultBlock,
})

-- The server's word to take a block's endurance (Block.spendEndurance), on the defender's client.
if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(function(module, command, args)
        if module ~= "StyleFramework" or command ~= "blockCost" or type(args) ~= "table" then
            return
        end
        local amount = tonumber(args.amount)
        local player = type(args.id) == "number" and getPlayerByOnlineID and getPlayerByOnlineID(args.id)
        if not amount or amount <= 0 or amount > 1 or not player or not player:isLocalPlayer() then
            return
        end
        player:getStats():remove(CharacterStat.ENDURANCE, amount)
    end)
end

return SF
