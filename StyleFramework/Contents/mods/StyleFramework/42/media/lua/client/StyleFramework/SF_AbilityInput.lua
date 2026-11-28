-- Ability keys (SF_Options.lua): each slot's key uses what the player put in that slot (SF_Abilities.lua), and the
-- Abilities key opens the Styles tab's ability picker (SF_InfoTab.lua). A refusal says why over the player's head.
-- Nothing is slotted for the player; when they come to know an ability, they're told once and pointed at the picker.
local SF = require "StyleFramework/SF_Abilities"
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

-- Says why an ability wasn't used, over the player's head.
function SF.reportAbility(character, ok, why, arg)
    if ok then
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

Events.OnKeyPressed.Add(function(key)
    if key == Keyboard.KEY_NONE or isGamePaused() then
        return
    end
    -- The keyboard drives player 0; controller players use the window's buttons.
    local character = getSpecificPlayer(0)
    if not character or character:isDead() then
        return
    end
    if SFO.abilitiesKey and key == SFO.abilitiesKey:getValue() then
        if SF.toggleAbilities then
            SF.toggleAbilities(character)
        end
        return
    end
    for slot, option in ipairs(SFO.abilityKeys or {}) do
        if key == option:getValue() then
            local ok, why, arg = SF.useAbilitySlot(character, slot)
            SF.reportAbility(character, ok, why, arg)
            return
        end
    end
end)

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
