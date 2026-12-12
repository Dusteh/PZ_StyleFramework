-- Saved chains, presets, the combo, and default chains (moved from SF_Moves.lua, which requires this file and calls
-- SavedChains.setup(SF, deps) once; mods use them through SF_Moves.lua as before). Loading this file alone defines
-- nothing: setup puts the functions and constants on SF and registers the built-in presets.
local SavedChains = {}

-- Set by SavedChains.setup: the framework, and SF_Moves.lua's chainShape(refs) and styleSteps(style).
local SF, chainShape, styleSteps

-- The functions setup puts on SF.
local api = {}

-- Saved chains -----------------------------------------------------------------------------------------------------
-- Named chains the player keeps (choices.savedChains: name -> refs). Using one (SF.useSavedChain) makes it the chain
-- in use and remembers its name (choices.chainName) until the chain is set any other way; updating the one in use
-- (SF.saveChain under its name) changes the chain in use too. A saved chain naming a move that isn't loaded (its mod
-- removed) is kept as it is, but can't be used until the move is back.

local function savedChains(character)
    local mine = SF._choices(character)
    if type(mine.savedChains) ~= "table" then
        mine.savedChains = {}
    end
    return mine.savedChains
end

local function copyRefs(refs)
    local copy = {}
    for i, ref in ipairs(refs) do
        copy[i] = ref
    end
    return copy
end

-- A chain name trimmed of spaces at its ends, or nil with the reason it isn't one.
function api.cleanChainName(name)
    if type(name) ~= "string" then
        return nil, "a name is text"
    end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then
        return nil, "a name can't be empty"
    end
    if #name > SF.MAX_CHAIN_NAME then
        return nil, "a name is at most " .. SF.MAX_CHAIN_NAME .. " characters"
    end
    return name
end

-- getSavedChains(character): every saved chain, { name, chain } (copies), sorted by name, case aside.
function api.getSavedChains(character)
    local list = {}
    for name, refs in pairs(savedChains(character)) do
        list[#list + 1] = { name = name, chain = copyRefs(refs) }
    end
    table.sort(list, function(a, b)
        local la, lb = a.name:lower(), b.name:lower()
        if la ~= lb then
            return la < lb
        end
        return a.name < b.name
    end)
    return list
end

-- getSavedChain(character, name): the saved chain's refs (a copy), or nil.
function api.getSavedChain(character, name)
    local refs = savedChains(character)[name]
    return refs and copyRefs(refs) or nil
end

-- saveChain(character, name, refs): keeps refs (1 to SF.maxChainLength() move refs) under the name, replacing any
-- chain saved under it (always allowed, even at SF.MAX_SAVED_CHAINS). Returns the name as kept, or nil and the reason.
function api.saveChain(character, name, refs)
    local clean, problem = SF.cleanChainName(name)
    if not clean then
        return nil, problem
    end
    local shaped, why = chainShape(refs)
    if not shaped then
        return nil, why
    end
    local saved = savedChains(character)
    if not saved[clean] then
        local count = 0
        for _ in pairs(saved) do
            count = count + 1
        end
        if count >= SF.MAX_SAVED_CHAINS then
            return nil, "at most " .. SF.MAX_SAVED_CHAINS .. " saved chains"
        end
    end
    saved[clean] = copyRefs(refs)
    if SF._choices(character).chainName == clean then
        -- The chain in use is this one: it changes with it, if every move is loaded.
        local ok = pcall(SF.setChain, character, refs)
        if ok then
            SF._choices(character).chainName = clean
        end
    end
    if SF.trace then
        if SF.trace then
            print("[StyleFramework] chain_saved name=" .. clean .. " player=" .. tostring(character:getPlayerNum()))
        end
    end
    return clean
end

-- renameChain(character, from, to): true, or nil and the reason (no such chain, or the new name is taken).
function api.renameChain(character, from, to)
    local saved = savedChains(character)
    if not saved[from] then
        return nil, "no saved chain '" .. tostring(from) .. "'"
    end
    local clean, problem = SF.cleanChainName(to)
    if not clean then
        return nil, problem
    end
    if clean ~= from and saved[clean] then
        return nil, "a chain is already saved as '" .. clean .. "'"
    end
    if clean ~= from then
        saved[clean] = saved[from]
        saved[from] = nil
        local mine = SF._choices(character)
        if mine.chainName == from then
            mine.chainName = clean
        end
    end
    return clean
end

-- deleteChain(character, name): forgets it; true if there was one.
function api.deleteChain(character, name)
    local saved = savedChains(character)
    if not saved[name] then
        return false
    end
    saved[name] = nil
    local mine = SF._choices(character)
    if mine.chainName == name then
        mine.chainName = nil -- the chain stays in use, no longer a saved one
    end
    return true
end

-- useSavedChain(character, name): makes the saved chain the chain in use. true, or nil and the reason (no such
-- chain, or a move in it isn't loaded).
function api.useSavedChain(character, name)
    local refs = savedChains(character)[name]
    if not refs then
        return nil, "no saved chain '" .. tostring(name) .. "'"
    end
    local ok, problem = pcall(SF.setChain, character, refs)
    if not ok then
        return nil, tostring(problem)
    end
    SF._choices(character).chainName = name
    if SF.trace then
        if SF.trace then
            print("[StyleFramework] chain_used name=" .. name .. " player=" .. tostring(character:getPlayerNum()))
        end
    end
    return true
end

-- getChainName(character): the saved chain the chain in use is, or nil.
function api.getChainName(character)
    local mine = SF._choices(character)
    if mine.chainName and type(mine.savedChains) == "table" and mine.savedChains[mine.chainName] then
        return mine.chainName
    end
    return nil
end

-- Whether the item is a melee weapon: what a chain of the player's own swings.
function api.isMeleeWeapon(item)
    return item ~= nil and instanceof(item, "HandWeapon") and not item:isRanged()
end

-- The player's chain as steps, when it's set and every move in it is loaded; else nil. Past the limit (the server
-- lowered it), only its first SF.maxChainLength() moves.
local function playerSteps(character)
    local chain = SF._choices(character).chain
    if type(chain) ~= "table" or #chain < 1 then
        return nil
    end
    local steps = {}
    for i = 1, math.min(#chain, SF.maxChainLength()) do
        steps[i] = SF.resolveMove(chain[i])
        if not steps[i] then
            return nil
        end
    end
    return steps
end

-- getCombo(character): the steps the character's swings go through now, and their source: "player" (the player's
-- chain, on a melee weapon in the main hand), or the attacking style's id (its combo), or a chain source's (with
-- the window it gives, if it does). nil with none: the game's own swing.
-- registerChainSource(id, fn): what a mod's own weapon swings. fn(character) gives the chain (move refs, as
-- SF.setChain takes) for what the character holds now, or nil to leave it alone; it's asked on every update, so it
-- must be quick. It comes before the player's chain and the style's combo, after a running technique. A chain with a
-- move that isn't loaded is left out. fn may give a second value, a string naming the chain: the swings start over
-- when it changes. A third, a number, is the seconds after a swing ends (or after the attack hold that follows it) that
-- the next one still goes on through the chain (else the attacking style's window, or 1).
local chainSources = {}
function api.registerChainSource(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then
        error("StyleFramework.registerChainSource: expected an id and a function", 2)
    end
    chainSources[#chainSources + 1] = { id = id, fn = fn }
end

local function sourceSteps(character)
    for _, source in ipairs(chainSources) do
        local refs, name, window = source.fn(character)
        local steps = {}
        for i, ref in ipairs(refs or {}) do
            steps[i] = SF.resolveMove(ref)
        end
        if #steps > 0 and #steps == #refs then
            return steps, "source:" .. source.id .. ":" .. tostring(name or ""), window
        end
    end
    return nil
end

function api.getCombo(character)
    -- A running technique (SF_Techniques.lua) takes the swings while it lasts.
    if SF._Techniques then
        local steps, source = SF._Techniques.combo(character)
        if steps then
            return steps, source
        end
    end
    local given, givenSource, givenWindow = sourceSteps(character)
    if given then
        return given, givenSource, givenWindow
    end
    local style = SF.getAttackStyle and SF.getAttackStyle(character)
    if style and style.attacks.customChain == false then
        return styleSteps(style), style.id
    end
    local steps = SF.isMeleeWeapon(character:getPrimaryHandItem()) and playerSteps(character)
    if steps then
        return steps, "player"
    end
    if style then
        return styleSteps(style), style.id
    end
    -- No style attacking in this grip (the weapon rests in one hand, its style takes both): the combo of the style
    -- that takes the held weapon, whichever hand it's in. Its moves play once the grip brings the style in.
    local weapon = character:getPrimaryHandItem()
    if SF.isMeleeWeapon(weapon) then
        local owner = SF.itemStyles(character, weapon, function(s)
            return s.attacks ~= nil
        end)[1]
        if owner then
            return styleSteps(owner), owner.id
        end
    end
    return nil
end

-- The SFMove value a step plays now: a library move always; a style's own only while its style is active.
function api.stepMove(character, step)
    if not step then
        return ""
    end
    if not step.style then
        return step.move
    end
    for _, slot in ipairs(SF.SLOTS) do
        local active = SF.getActiveStyle(character, slot)
        if active and active.id == step.style then
            return step.move
        end
    end
    return ""
end

-- The styles that accept the item (an item or a full type; nil: empty hands), enabled and known to the character,
-- best priority first, then registration order; with `want(style)`, only those it says yes to. Whatever slot the
-- item is in now: for what an item is "for" (its default chain, guard, rest grip, heavy), not what's active.
function api.itemStyles(character, item, want)
    local key = type(item) == "string" and item or SF.itemKey(item)
    local list = {}
    for _, style in ipairs(SF.getStyles()) do
        if style.accepts[key] and SF.isEnabled(character, style.id) and SF._knownBy(style, character) and
                (not want or want(style)) then
            list[#list + 1] = style
        end
    end
    table.sort(list, function(a, b)
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        return a.index < b.index
    end)
    return list
end

-- Built-in read-only preset chains shown in the chain editor's dropdown (game defaults + any registered by mods).
local presetChains, presetOrder -- made by setup: name -> refs; names in registration order

function api.registerPresetChain(name, refs)
    if type(name) ~= "string" or name == "" or type(refs) ~= "table" or #refs == 0 then
        return false
    end
    if not presetChains[name] then
        presetOrder[#presetOrder + 1] = name
    end
    presetChains[name] = copyRefs(refs)
    return true
end

function api.getPresetChain(name)
    local refs = name and presetChains[name]
    if not refs then return nil end
    for i = 1, #refs do
        if not SF.resolveMove(refs[i]) then return nil end
    end
    return copyRefs(refs)
end

function api.getPresetChains()
    local list = {}
    for _, name in ipairs(presetOrder) do
        local refs = SF.getPresetChain(name)
        if refs then
            list[#list + 1] = { name = name, chain = refs, preset = true }
        end
    end
    return list
end

-- The kind of melee weapon an item is, as the game tells them apart (its swing animation and two-handedness):
-- "knife", "heavy", "spear", "twohanded" or "onehanded"; nil for anything that isn't a melee weapon.
function api.weaponKind(item)
    if not SF.isMeleeWeapon(item) then
        return nil
    end
    local swing = tostring(item.getSwingAnim and item:getSwingAnim() or ""):lower()
    if swing == "stab" then
        return "knife"
    elseif swing == "heavy" then
        return "heavy"
    elseif swing == "spear" then
        return "spear"
    end
    return item:isTwoHandWeapon() and "twohanded" or "onehanded"
end

-- defaultChain(character, item): a new chain (SF.newChainLength() refs) from the item's own moves: the combo of the
-- first style that takes it (repeated to fill the swings), else the game's swings for its kind. nil when it's no
-- melee weapon and no style takes it.
function api.defaultChain(character, item)
    local source
    local style = SF.itemStyles(character, item, function(s)
        return s.attacks ~= nil and s.attacks.customChain ~= false
    end)[1]
    if style then
        source = {}
        for i, name in ipairs(style.attacks.combo) do
            source[i] = style.id .. ":" .. name
        end
    else
        source = SF.DEFAULT_CHAINS[SF.weaponKind(item) or ""]
    end
    if not source or #source == 0 then
        return nil
    end
    local chain = {}
    for i = 1, SF.newChainLength() do
        local ref = source[(i - 1) % #source + 1]
        if not SF.resolveMove(ref) then
            return nil
        end
        chain[i] = ref
    end
    return chain
end

-- The style whose heavy attack the held weapon uses: the attacking style if it has one, else the first style that
-- takes the main hand's item and has one (so heavies work whichever grip the chain has it in).
function api.heavyStyle(character)
    local style = SF.getAttackStyle and SF.getAttackStyle(character)
    if style and style.attacks.heavy then
        return style
    end
    return SF.itemStyles(character, character:getPrimaryHandItem(), function(s)
        return s.attacks ~= nil and s.attacks.heavy ~= nil
    end)[1]
end

-- Puts the constants and functions above on sf, with fresh presets, and registers the built-in ones.
-- deps: { chainShape = SF_Moves.lua's chainShape(refs), styleSteps = SF_Moves.lua's styleSteps(style) }.
function SavedChains.setup(sf, deps)
    SF, chainShape, styleSteps = sf, deps.chainShape, deps.styleSteps
    presetChains, presetOrder = {}, {}
    SF.MAX_SAVED_CHAINS = 50
    SF.MAX_CHAIN_NAME = 40
    for name, fn in pairs(api) do
        SF[name] = fn
    end
    -- The game's own swings for a kind of weapon, as library moves: what a default chain is for an item no style
    -- takes. Keyed by the weapon's kind (SF.weaponKind); other mods may change them (SF.DEFAULT_CHAINS[kind] = refs).
    SF.DEFAULT_CHAINS = {
        onehanded = { "sf.1h_side", "sf.1h_side_b", "sf.1h_overhead", "sf.1h_uppercut" },
        twohanded = { "sf.2h_side", "sf.2h_side_b", "sf.2h_overhead", "sf.2h_uppercut" },
        knife = { "sf.knife_stab", "sf.1h_side", "sf.knife_stab", "sf.1h_uppercut" },
        spear = { "sf.spear_thrust", "sf.spear_overhead", "sf.spear_thrust_power", "sf.spear_lunge" },
        heavy = { "sf.heavy_side", "sf.heavy_overhead", "sf.heavy_side_power", "sf.heavy_overhead_power" },
    }
    SF.registerPresetChain("Default: One-Handed", SF.DEFAULT_CHAINS.onehanded)
    SF.registerPresetChain("Default: Two-Handed", SF.DEFAULT_CHAINS.twohanded)
    SF.registerPresetChain("Default: Knife", SF.DEFAULT_CHAINS.knife)
    SF.registerPresetChain("Default: Spear", SF.DEFAULT_CHAINS.spear)
    SF.registerPresetChain("Default: Heavy", SF.DEFAULT_CHAINS.heavy)
end

return SavedChains
