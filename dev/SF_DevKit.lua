-- Style Framework dev kit (never ships; ./deploy.sh copies it in, --release leaves it out). Registers sample
-- styles that print when they switch, so the selector can be watched in game with -debug:
--
--   SFDevKit.status()        the loadout, the candidates and the active style
--   SFDevKit.choose(id)      pick a style (it wins whenever it fits)
--   SFDevKit.toggle(id)      enable / disable a style
--   SFDevKit.trace(on)       the framework's own trace lines
--   SFDevKit.give()          a katana and a ring, to try the sample styles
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

-- Two styles share the long blade, so choose() has something to do.
sample{ id = "sf_dev_unarmed", name = "Dev: Unarmed", match = { emptyHanded = true } }
sample{ id = "sf_dev_ringed", name = "Dev: Ringed fist", priority = 5,
    match = { emptyHanded = true, worn = { location = "base:right_ringfinger" } } }
sample{ id = "sf_dev_blade", name = "Dev: Long blade", priority = 1,
    match = { primary = { categories = { "base:long_blade" } } } }
sample{ id = "sf_dev_blade_twohand", name = "Dev: Long blade, two hands",
    match = { primary = { categories = { "base:long_blade" } }, twoHanded = true } }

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
        (loadout.twoHanded and " (two hands)" or "") .. (loadout.aiming and ", aiming" or ""))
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
    say("added a katana and a gold ring")
end
