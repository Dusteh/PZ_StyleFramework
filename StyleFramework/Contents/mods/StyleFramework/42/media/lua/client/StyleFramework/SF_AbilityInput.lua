-- Ability keys (SF_Options.lua): each slot's key uses what the player put in that slot (SF_Abilities.lua), and the
-- Abilities key opens the Styles tab's ability picker (SF_InfoTab.lua). A refusal says why over the player's head.
-- Nothing is slotted for the player; when they come to know an ability, they're told once and pointed at the picker.
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_Channels"
local SFO = require "StyleFramework/SF_Options"

-- The key bound to a slot, as its name ("," say), or "" when unbound.
function SF.abilitySlotKeyName(slot)
    local option = SFO.abilityKeys and SFO.abilityKeys[slot]
    local key = option and option:getValue()
    if not key or key == Keyboard.KEY_NONE then
        return ""
    end
    return Keyboard.getKeyName(key) or ""
end

function SF.cycleAbilityKeyName()
    local option = SFO.cycleAbilityKey
    local key = option and option:getValue()
    if not key or key == Keyboard.KEY_NONE then
        return ""
    end
    return Keyboard.getKeyName(key) or ""
end

local function say(character, text, good)
    if not character then
        return
    end
    pcall(function()
        if good then
            HaloTextHelper.addGoodText(character, text)
        else
            HaloTextHelper.addBadText(character, text)
        end
    end)
end

-- Says why an ability wasn't used, over the player's head. Cooldowns are shown by the overhead bar instead.
function SF.reportAbility(character, ok, why, arg)
    if ok or why == "UI_SF_Ability_Recharging" then
        return
    end
    why = why or "UI_SF_Ability_Cannot"
    say(character, arg ~= nil and getText(why, arg) or getText(why), false)
end

-- useAbilityWithFeedback(character, id): uses an ability, saying why not if it can't (the window's Use button).
function SF.useAbilityWithFeedback(character, id)
    local ok, why, arg = SF.useAbility(character, id)
    SF.reportAbility(character, ok, why, arg)
    return ok
end

local slotDown = {} -- slot -> true while the slot's key is physically held down
local slotHold = {} -- slot -> true while hold-to-repeat is armed for a non-channeled ability
local lastUsedSlot = nil -- preferred slot to display in the overhead cooldown bar

-- Whether the local player is currently holding down a repeat-cast or hold-channel hotkey.
function SF.isAbilityHeld(character, abilityId)
    if not character or character ~= getSpecificPlayer(0) then
        return false
    end
    for slot, down in pairs(slotDown) do
        if down then
            local ab = SF.getAbilitySlot(character, slot)
            local active = slotHold[slot] or (ab and SF.isChanneling and SF.isChanneling(character, ab.id))
            if active then
                if not abilityId or (ab and ab.id == abilityId) then
                    return true
                end
            end
        end
    end
    return false
end

local function canRepeat(ability)
    return ability ~= nil
        and ability.holdRepeat ~= false
        and not (SF.isChannelAbility and SF.isChannelAbility(ability.id))
end

local function chatFocused()
    local chat = ISChat and ISChat.instance
    local entry = chat and chat.textEntry
    return entry ~= nil and type(entry.isFocused) == "function" and entry:isFocused() == true
end

Events.OnKeyPressed.Add(function(key)
    if key == Keyboard.KEY_NONE or isGamePaused() then
        return
    end
    local character = getSpecificPlayer(0)
    if not character or character:isDead() then
        return
    end
    if SFO.abilitiesKey and key == SFO.abilitiesKey:getValue() then
        if SF.toggleAbilities then
            SF.toggleAbilities(character)
        end
    elseif SFO.cycleAbilityKey and key == SFO.cycleAbilityKey:getValue() and not chatFocused() then
        if SF.cycleActiveAbility then
            local chosen = SF.cycleActiveAbility(character)
            if chosen then
                say(character, getText("UI_SF_ActiveAbility_Cycled", getText(chosen.name)), true)
            else
                say(character, getText("UI_SF_ActiveAbility_None"), false)
            end
        end
    end
end)

-- Forgets every held slot (no player, dead, or typing in the chat).
local function releaseAllSlots()
    for slot in pairs(slotDown) do
        slotDown[slot] = nil
        slotHold[slot] = nil
    end
end

-- Whether a slot's key option is bound and its key is down now.
local function slotKeyDown(option)
    local key = option and option:getValue() or Keyboard.KEY_NONE
    return key ~= Keyboard.KEY_NONE and isKeyDown(key)
end

-- Key up: a hold channel still channeling stops ("released"); the slot is no longer down or held.
local function releaseSlot(character, slot)
    if slotDown[slot] then
        local ab = SF.getAbilitySlot(character, slot)
        if ab and SF.isHoldChannel and SF.isHoldChannel(ab.id, character)
            and SF.isChanneling and SF.isChanneling(character, ab.id) then
            SF.stopChannel(character, ab.id, "released")
        end
    end
    slotDown[slot] = nil
    slotHold[slot] = nil
end

-- Fresh key-down: fire immediately and arm hold-to-repeat for non-channeled abilities.
local function pressSlot(character, slot)
    slotDown[slot] = true
    lastUsedSlot = slot
    local ok, why, arg = SF.useAbilitySlot(character, slot)
    SF.reportAbility(character, ok, why, arg)
    local ability = SF.getAbilitySlot(character, slot)
    slotHold[slot] = canRepeat(ability) and (ok or why == "UI_SF_Ability_Recharging") or nil
end

-- Held down: silently wait through cooldown, then cast again until endurance runs out.
local function repeatSlot(character, slot)
    local ability = SF.getAbilitySlot(character, slot)
    if not canRepeat(ability) then
        slotHold[slot] = nil
    elseif SF.abilityCooldownLeft(character, ability.id) <= 0 then
        lastUsedSlot = slot
        local ok, why, arg = SF.useAbilitySlot(character, slot)
        if not ok and why ~= "UI_SF_Ability_Recharging" then
            SF.reportAbility(character, ok, why, arg)
            slotHold[slot] = nil
        end
    end
end

-- Poll SF HK 1..3 via isKeyDown so casts fire on key-down (not release) and non-channeled abilities repeat smoothly
-- while held until endurance runs out or the key is released.
Events.OnTick.Add(function()
    if isGamePaused() or not isKeyDown then
        return
    end
    local character = getSpecificPlayer(0)
    if not character or character:isDead() or chatFocused() then
        releaseAllSlots()
        return
    end
    for slot, option in ipairs(SFO.abilityKeys or {}) do
        if not slotKeyDown(option) then
            releaseSlot(character, slot)
        elseif not slotDown[slot] then
            pressSlot(character, slot)
        elseif slotHold[slot] then
            repeatSlot(character, slot)
        end
    end
end)

-- Overhead cooldown bar: drawn above the local player's head while a slotted ability, or the one their attacks wait for
-- (SF.registerAttackHold), is recharging.
-- The game stands the text over the player's head (HaloTextHelper, and its action bar) on a line TEXT_LIFT pixels above
-- the feet, and stacks it upwards. A standing head reaches about 115, so the bar goes between the two.
local TEXT_LIFT = 128
local BAR_GAP = 2 -- from that line down to the bar
local BAR_W, BAR_H = 56, 7

local function activeCooldownAbility(character)
    if lastUsedSlot then
        local ab = SF.getAbilitySlot(character, lastUsedSlot)
        if ab and SF.abilityCooldownLeft(character, ab.id) > 0 then
            return ab
        end
    end
    local _, waitedFor = SF.attacksHeld(character)
    if waitedFor and SF.abilityCooldownLeft(character, waitedFor) > 0 then
        return SF.getAbility(waitedFor)
    end
    for slot = 1, SF.ABILITY_SLOTS do
        local ab = SF.getAbilitySlot(character, slot)
        if ab and SF.abilityCooldownLeft(character, ab.id) > 0 then
            return ab
        end
    end
    return nil
end

-- cooldownBarBox(character): the bar's x, y, width and height on screen, then the y the game's overhead text stands on.
function SF.cooldownBarBox(character)
    local zoom = getCore():getZoom(0)
    local x, y, z = character:getX(), character:getY(), character:getZ()
    local middle = (IsoUtils.XToScreen(x, y, z, 0) - getCameraOffX() - character:getOffsetX()) / zoom
    local line = (IsoUtils.YToScreen(x, y, z, 0) - getCameraOffY() - character:getOffsetY() - TEXT_LIFT) / zoom
    local w, h = BAR_W / zoom, BAR_H / zoom
    -- 1 for the bar's border, which doesn't shrink with the zoom
    return middle - w / 2, line + BAR_GAP / zoom + 1, w, h, line
end

if Events and Events.OnPreUIDraw then
    Events.OnPreUIDraw.Add(function()
        local character = getSpecificPlayer and getSpecificPlayer(0)
        if not character or character:isDead() or not IsoUtils or not getRenderer then
            return
        end
        local ability = activeCooldownAbility(character)
        if not ability then
            return
        end
        local left = SF.abilityCooldownLeft(character, ability.id)
        local total = SF.abilityCooldown(character, ability)
        if left <= 0 or total <= 0 then
            return
        end
        local frac = math.min(1, math.max(0, left / total))
        local x, y, w, h = SF.cooldownBarBox(character)
        local c = ability.colour or { 0.75, 0.85, 1.0 }
        local r = getRenderer()
        r:render(nil, x - 1, y - 1, w + 2, h + 2, 0.05, 0.05, 0.08, 0.80, nil)
        r:render(nil, x, y, w * frac, h, c[1], c[2], c[3], 0.95, nil)
    end)
end

-- Newly known abilities: each one once per character (remembered in its modData), checked each game minute
-- (reading a book takes far longer) and when a character is made.
local function announce(character)
    if not character or character:isDead() or not character:isLocalPlayer() then
        return
    end
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    md.SFAbilities.seen = md.SFAbilities.seen or {}
    local seen = md.SFAbilities.seen
    for _, ability in ipairs(SF.knownAbilities(character)) do
        if not seen[ability.id] then
            seen[ability.id] = true
            local keyName = SFO.abilitiesKey and SFO.abilitiesKey:getValue() ~= Keyboard.KEY_NONE
                and Keyboard.getKeyName(SFO.abilitiesKey:getValue()) or nil
            say(character, getText("UI_SF_Ability_Learned", getText(ability.name))
                .. (keyName and " [" .. keyName .. "]" or ""), true)
            SF._Abilities.log("ability_learned", { ability = ability.id })
        end
    end
end
SF._Abilities.announce = announce

Events.EveryOneMinute.Add(function()
    for i = 0, getNumActivePlayers() - 1 do
        announce(getSpecificPlayer(i))
    end
end)

Events.OnCreatePlayer.Add(function(_, character)
    announce(character)
end)

return SF
