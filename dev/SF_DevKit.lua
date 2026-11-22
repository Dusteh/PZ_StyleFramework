-- Style Framework dev kit (never ships; ./deploy.sh copies it in, --release leaves it out). Registers sample
-- styles that print when they switch, so the selector can be watched in game with -debug:
--
--   SFDevKit.status()        the loadout, the candidates and the active style
--   SFDevKit.choose(id)      pick a style (it wins whenever it fits)
--   SFDevKit.toggle(id)      enable / disable a style
--   SFDevKit.trace(on)       the framework's own trace lines
--   SFDevKit.give()          a katana, a gold ring and a flashlight, to try the sample styles
local SF = require "StyleFramework/SF_API"

SFDevKit = {}

local function say(message)
    print("[SFDevKit] " .. message)
end

local function sample(definition)
    definition.group = "Dev kit"
    definition.onActivate = function(character)
        say(definition.id .. " active")
        character:setHaloNote(definition.name)
    end
    definition.onDeactivate = function()
        say(definition.id .. " inactive")
    end
    SF.registerStyle(definition)
end

-- Three styles fit a long blade (any grip, two hands, one hand), so choose() has something to do; the off-hand
-- style fits a free off-hand item (a torch, a second weapon).
sample{ id = "sf_dev_unarmed", name = "Dev: Unarmed", match = { emptyHanded = true } }
sample{ id = "sf_dev_ringed", name = "Dev: Ringed fist", priority = 5,
    match = { emptyHanded = true, worn = { location = "base:right_ringfinger" } } }
sample{ id = "sf_dev_blade", name = "Dev: Long blade", priority = 1,
    match = { primary = { categories = { "base:longblade" } } } }
sample{ id = "sf_dev_blade_twohand", name = "Dev: Long blade, two hands",
    match = { primary = { categories = { "base:longblade" } }, twoHanded = true } }
sample{ id = "sf_dev_blade_onehand", name = "Dev: Long blade, one hand",
    match = { primary = { categories = { "base:longblade" } }, oneHanded = true } }
sample{ id = "sf_dev_offhand", name = "Dev: Something in the off hand", priority = 2, match = { offHanded = true } }

local function player()
    return getSpecificPlayer(0)
end

function SFDevKit.status()
    local character = player()
    local loadout = SF.getLoadout(character)
    local function name(item)
        return item and item:getFullType() or "-"
    end
    say("primary " .. name(loadout.primary) .. ", secondary " .. name(loadout.secondary) ..
        " (" .. (loadout.twoHanded and "two hands" or loadout.oneHanded and "one hand" or
        loadout.offHanded and "off hand in use" or "empty hands") .. ")" .. (loadout.aiming and ", aiming" or ""))
    for location, item in pairs(loadout.worn) do
        say("  worn " .. location .. ": " .. item:getFullType())
    end
    local candidates = SF.getCandidates(character, loadout)
    for _, style in ipairs(candidates) do
        say("  candidate " .. style.id .. " (priority " .. style.priority .. ")")
    end
    if #candidates == 0 then
        say("  no candidates")
    end
    -- The saved choices, read straight from modData (the dev kit may; other mods use SF.choose / SF.isEnabled).
    local saved = character:getModData().StyleFramework or {}
    local disabled = {}
    for id in pairs(saved.disabled or {}) do
        disabled[#disabled + 1] = id
    end
    say("  choices (newest first): " .. (saved.recent and #saved.recent > 0 and table.concat(saved.recent, ", ")
        or "none") .. "; disabled: " .. (#disabled > 0 and table.concat(disabled, ", ") or "none"))
    local active = SF.getActiveStyle(character)
    say("active: " .. (active and active.id or "none") .. "; SFStyle=" ..
        tostring(character:getVariableString("SFStyle")))
end

function SFDevKit.choose(id)
    SF.choose(player(), id)
    SFDevKit.status()
end

function SFDevKit.toggle(id)
    local character = player()
    SF.setEnabled(character, id, not SF.isEnabled(character, id))
    say(id .. (SF.isEnabled(character, id) and " enabled" or " disabled"))
end

function SFDevKit.trace(on)
    SF.trace = on ~= false
end

function SFDevKit.give()
    local inventory = player():getInventory()
    inventory:AddItem("Base.Katana")
    inventory:AddItem("Base.Ring_Right_RingFinger_Gold")
    inventory:AddItem("Base.HandTorch")
    say("added a katana, a gold ring and a flashlight")
end
