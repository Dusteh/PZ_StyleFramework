-- Moves, the player's chain, and guard, rest and sneak poses.
--
--   local SF = require "StyleFramework/SF_Moves"
--
-- The move library: moves any chain may use, each a complete swing (a clip with its own hit point). A library
-- move's AnimSet node needs only SFMove (the move's id) and AimFloorAnim false, so it plays whatever the style.
-- Style Framework registers the game's own swings (SF_MoveLibrary.lua, by tools/gen_move_library.py); other mods
-- add their own the same way, shipping their nodes with them:
--
--   SF.registerMove{
--       id = "mymod.spin_cut",          -- unique, prefixed with your mod's and a dot ("sf." is the framework's);
--                                       -- letters, digits, _ . - (at most 64): the relay's id shape
--       name = "UI_MyMod_Move_SpinCut", -- translation key (or plain text)
--       group = "UI_MyMod_MoveGroup",   -- optional: the heading the picker lists it under
--       description = "...",            -- optional
--       clip = "MyMod_SpinCut",         -- optional: the clip its node plays, for the editor's preview
--       grip = "one",                   -- optional: "one" (the main hand) or "two" (both hands): how the weapon is
--                                       -- held for the move (SF_Grip.lua); omitted, the grip stays as it is
--   }
--
-- The chain: one per player, kept whatever they hold. 1 to SF.maxChainLength() moves (the Moves per Chain sandbox
-- option, at least 2; 4 by default, and a new chain's length, SF.DEFAULT_CHAIN_LENGTH), each a library move's id or a
-- style's own move ("<style id>:<move>", from a style with attacks that allows it: attacks.customChain ~= false).
-- A style's own move takes its style's slot as its grip (both hands "two", the main hand "one"), and plays only
-- while that style is active; otherwise that swing is the game's own. With no chain of the player's own, the
-- attacking style's combo is the chain. Before each swing the weapon is moved to the next move's grip
-- (SF_Grip.lua).
--
--   SF.setChain(character, { "sf.2h_side", "sf.1h_overhead", "photonsword:cut1", "sf.2h_uppercut_power" })
--   SF.setChain(character, nil)             -- back to the held style's own combo
--   SF.getChain(character)                  -- the chain set (a copy), or nil
--   SF.getCombo(character)                  -- the steps the swings go through now, and where they come from
--   SF.resolveMove(ref)                     -- one chain entry as a step, or nil when it isn't loaded
--   SF.chainMoves(character)                -- what a chain may use: the library, then styles' own moves
--   SF.saveChain(character, name, refs), SF.getSavedChains(character), SF.getSavedChain(character, name),
--   SF.renameChain(character, from, to), SF.deleteChain(character, name), SF.useSavedChain(character, name),
--   SF.getChainName(character)              -- named chains the player keeps; using one makes it the chain in use
--   SF.maxChainLength()                     -- the most moves a chain may have (sandbox: Moves per Chain)
--   SF.defaultChain(character, item)        -- a new chain from the item's own moves: its style's combo, else the
--                                           -- game's swings for its kind (SF.DEFAULT_CHAINS, by SF.weaponKind)
--
-- Guard poses: what the character holds while the Guard key is down (SF_Guard.lua), picked per item. A pose's
-- AnimSet nodes (idle standing, and the pose baked over the walk in the walk-speed folders) need SFGuard true and
-- SFGuardPose (the pose's id), plus SFWalking picking between them.
--
--   SF.registerGuardPose{ id = "mymod.high", name, group, description, clip, grip = "two" }
--   SF.setGuardPose(character, item, id)    -- the pose for an item (an item, a full type); nil for the default
--   SF.getGuardPose(character, item)        -- the pose in use for it: the player's pick, else the item's style's
--                                           -- `guard` (a pose id in its registration), else nil
--
-- Rest poses: what the character holds standing with a melee weapon, not aiming or guarding, picked per item the
-- same way (SF.registerRestPose, SF.setRestPose, SF.getRestPose; a style's `rest` field is the default). Nodes in
-- the idle state need SFRestPose (the pose's id). The weapon rests in the pose's grip (SF_Grip.lua). Sneak poses
-- are the same while sneaking (SF.registerSneakPose, SF.setSneakPose, SF.getSneakPose; a style's `sneak` field;
-- SFSneakPose).
--
-- Nothing new goes over the network for moves: the move each swing plays is already relayed (SFMove), and every
-- client has the library's nodes. The guard, rest and sneak poses are relayed (SFGuardPose, SFRestPose, SFSneakPose).
local SF = require "StyleFramework/SF_API"

SF.DEFAULT_CHAIN_LENGTH = 4 -- a new chain's length (Default, the editor's start), within the limit
SF.CHAIN_LENGTH = SF.DEFAULT_CHAIN_LENGTH -- the old name, kept for mods that read it
SF.MIN_CHAIN_LIMIT = 2 -- the least the sandbox option may set

-- The most moves a chain may have: the Moves per Chain sandbox option (StyleFramework.MaxChainLength), at least 2.
-- A chain longer than it (the server lowered it) swings its first moves only, and must be shortened to be saved.
function SF.maxChainLength()
    local page = SandboxVars and SandboxVars.StyleFramework
    local n = tonumber(page and page.MaxChainLength) or SF.DEFAULT_CHAIN_LENGTH
    return math.max(SF.MIN_CHAIN_LIMIT, math.floor(n))
end

-- A new chain's length: SF.DEFAULT_CHAIN_LENGTH, within the limit.
function SF.newChainLength()
    return math.min(SF.DEFAULT_CHAIN_LENGTH, SF.maxChainLength())
end

-- Whether refs is a list of move refs a chain may be (1 to SF.maxChainLength() strings); else false and why.
local function chainShape(refs)
    local max = SF.maxChainLength()
    if type(refs) ~= "table" or #refs < 1 or #refs > max then
        return false, "a chain is 1 to " .. max .. " moves"
    end
    for i = 1, #refs do
        if type(refs[i]) ~= "string" then
            return false, "a chain is 1 to " .. max .. " moves"
        end
    end
    return true
end
SF.GRIPS = { one = "primary", two = "both" } -- a grip, and the slot an item held that way is in

local ID_PATTERN = "^[%w_%.%-]+$"
local moves, moveOrder = {}, {}

local function checkId(kind, id)
    if type(id) ~= "string" or not id:find(ID_PATTERN) or not id:find(".", 1, true) or #id > 64 then
        error("StyleFramework.register" .. kind .. ": id must be prefixed with a mod's name and a dot " ..
            "(\"mymod.cut\"): letters, digits, _ . - (at most 64)", 3)
    end
end

local function checkGrip(kind, grip)
    if grip ~= nil and not SF.GRIPS[grip] then
        error("StyleFramework.register" .. kind .. ": grip must be \"one\", \"two\" or nil", 3)
    end
end

local function copyOf(definition)
    local copy = {}
    for key, value in pairs(definition) do
        copy[key] = value
    end
    copy.name = copy.name or definition.id
    return copy
end

function SF.registerMove(definition)
    if type(definition) ~= "table" then
        error("StyleFramework.registerMove: expected a table", 2)
    end
    checkId("Move", definition.id)
    checkGrip("Move", definition.grip)
    if moves[definition.id] then
        error("StyleFramework.registerMove: a move '" .. definition.id .. "' is already registered", 2)
    end
    local move = copyOf(definition)
    move.index = #moveOrder + 1
    moves[move.id] = move
    moveOrder[#moveOrder + 1] = move.id
    return move
end

function SF.getMove(id)
    return moves[id]
end

-- Every registered move, in registration order.
function SF.getMoves()
    local list = {}
    for _, id in ipairs(moveOrder) do
        list[#list + 1] = moves[id]
    end
    return list
end

function SF.canCustomizeChain(styleId)
    local style = SF.getStyle(styleId)
    return style ~= nil and style.attacks ~= nil and style.attacks.customChain ~= false
end

-- The grip a style's own moves have: its slot's.
local function styleGrip(style)
    if style.slot == "both" then
        return "two"
    elseif style.slot == "primary" then
        return "one"
    end
    return nil
end
SF._styleGrip = styleGrip

local function ownMove(style, move)
    for _, name in ipairs(style.attacks and style.attacks.combo or {}) do
        if name == move then
            return true
        end
    end
    return false
end

-- resolveMove(ref): a chain entry as a step { ref, move (the SFMove value), grip, style (id, for a style's own
-- move), name, group, clip }, or nil when it isn't loaded.
function SF.resolveMove(ref)
    if type(ref) ~= "string" then
        return nil
    end
    local move = moves[ref]
    if move then
        return { ref = ref, move = ref, grip = move.grip, name = move.name, group = move.group, clip = move.clip }
    end
    local styleId, name = ref:match("^(.+):([^:]+)$")
    local style = styleId and SF.getStyle(styleId)
    if not style or not style.attacks or not ownMove(style, name) then
        return nil
    end
    local clips = style.attacks.clips or {}
    return { ref = ref, move = name, grip = styleGrip(style), style = style.id, name = name, group = style.name,
        clip = clips[name] }
end

-- A style's combo as steps.
local function styleSteps(style)
    local steps = {}
    for i, name in ipairs(style.attacks.combo) do
        steps[i] = SF.resolveMove(style.id .. ":" .. name)
    end
    return steps
end
SF._styleSteps = styleSteps

-- chainMoves(character): what a chain may use, as steps: the library's moves, then every style's own (styles
-- the character knows and hasn't disabled, with attacks that allow it; their group is the style's name).
function SF.chainMoves(character)
    local list = {}
    for _, id in ipairs(moveOrder) do
        list[#list + 1] = SF.resolveMove(id)
    end
    for _, style in ipairs(SF.getStyles()) do
        if SF.canCustomizeChain(style.id) and (not character or SF.isEnabled(character, style.id) and
                SF._knownBy(style, character)) then
            for _, step in ipairs(styleSteps(style)) do
                step.own = true
                list[#list + 1] = step
            end
        end
    end
    return list
end

function SF.setChain(character, chain)
    local mine = SF._choices(character)
    mine.chainName = nil -- set again by SF.useSavedChain when the chain is a saved one
    if chain == nil then
        mine.chain = nil
        return
    end
    local shaped, why = chainShape(chain)
    if not shaped then
        error("StyleFramework.setChain: " .. why, 2)
    end
    local copy = {}
    for i = 1, #chain do
        local step = SF.resolveMove(chain[i])
        if not step then
            error("StyleFramework.setChain: '" .. tostring(chain[i]) .. "' is neither a registered move nor a " ..
                "style's own (\"<style id>:<move>\")", 2)
        end
        if step.style and not SF.canCustomizeChain(step.style) then
            error("StyleFramework.setChain: style '" .. step.style .. "' keeps its moves to itself", 2)
        end
        copy[i] = chain[i]
    end
    mine.chain = copy
end

function SF.getChain(character)
    local chain = SF._choices(character).chain
    if type(chain) ~= "table" then
        return nil
    end
    local copy = {}
    for i, ref in ipairs(chain) do
        copy[i] = ref
    end
    return copy
end

-- Saved chains -----------------------------------------------------------------------------------------------------
-- Named chains the player keeps (choices.savedChains: name -> refs). Using one (SF.useSavedChain) makes it the chain
-- in use and remembers its name (choices.chainName) until the chain is set any other way; updating the one in use
-- (SF.saveChain under its name) changes the chain in use too. A saved chain naming a move that isn't loaded (its mod
-- removed) is kept as it is, but can't be used until the move is back.

SF.MAX_SAVED_CHAINS = 50
SF.MAX_CHAIN_NAME = 40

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
function SF.cleanChainName(name)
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
function SF.getSavedChains(character)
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
function SF.getSavedChain(character, name)
    local refs = savedChains(character)[name]
    return refs and copyRefs(refs) or nil
end

-- saveChain(character, name, refs): keeps refs (1 to SF.maxChainLength() move refs) under the name, replacing any
-- chain saved under it (always allowed, even at SF.MAX_SAVED_CHAINS). Returns the name as kept, or nil and the reason.
function SF.saveChain(character, name, refs)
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
        print("[StyleFramework] chain_saved name=" .. clean .. " player=" .. tostring(character:getPlayerNum()))
    end
    return clean
end

-- renameChain(character, from, to): true, or nil and the reason (no such chain, or the new name is taken).
function SF.renameChain(character, from, to)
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
function SF.deleteChain(character, name)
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
function SF.useSavedChain(character, name)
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
        print("[StyleFramework] chain_used name=" .. name .. " player=" .. tostring(character:getPlayerNum()))
    end
    return true
end

-- getChainName(character): the saved chain the chain in use is, or nil.
function SF.getChainName(character)
    local mine = SF._choices(character)
    if mine.chainName and type(mine.savedChains) == "table" and mine.savedChains[mine.chainName] then
        return mine.chainName
    end
    return nil
end

-- Whether the item is a melee weapon: what a chain of the player's own swings.
function SF.isMeleeWeapon(item)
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
-- chain, on a melee weapon in the main hand), or the attacking style's id (its combo). nil with neither: the game's
-- own swing.
function SF.getCombo(character)
    -- A running technique (SF_Techniques.lua) takes the swings while it lasts.
    if SF._Techniques then
        local steps, source = SF._Techniques.combo(character)
        if steps then
            return steps, source
        end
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
function SF.stepMove(character, step)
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
function SF.itemStyles(character, item, want)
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

-- The game's own swings for a kind of weapon, as library moves: what a default chain is for an item no style
-- takes. Keyed by the weapon's kind (SF.weaponKind); other mods may change them (SF.DEFAULT_CHAINS[kind] = refs).
SF.DEFAULT_CHAINS = {
    onehanded = { "sf.1h_side", "sf.1h_side_b", "sf.1h_overhead", "sf.1h_uppercut" },
    twohanded = { "sf.2h_side", "sf.2h_side_b", "sf.2h_overhead", "sf.2h_uppercut" },
    knife = { "sf.knife_stab", "sf.1h_side", "sf.knife_stab", "sf.1h_uppercut" },
    spear = { "sf.spear_thrust", "sf.spear_overhead", "sf.spear_thrust_power", "sf.spear_lunge" },
    heavy = { "sf.heavy_side", "sf.heavy_overhead", "sf.heavy_side_power", "sf.heavy_overhead_power" },
}

-- Built-in read-only preset chains shown in the chain editor's dropdown (game defaults + any registered by mods).
local presetChains = {}
local presetOrder = {}

function SF.registerPresetChain(name, refs)
    if type(name) ~= "string" or name == "" or type(refs) ~= "table" or #refs == 0 then
        return false
    end
    if not presetChains[name] then
        presetOrder[#presetOrder + 1] = name
    end
    presetChains[name] = copyRefs(refs)
    return true
end

function SF.getPresetChain(name)
    local refs = name and presetChains[name]
    if not refs then return nil end
    for i = 1, #refs do
        if not SF.resolveMove(refs[i]) then return nil end
    end
    return copyRefs(refs)
end

function SF.getPresetChains()
    local list = {}
    for _, name in ipairs(presetOrder) do
        local refs = SF.getPresetChain(name)
        if refs then
            list[#list + 1] = { name = name, chain = refs, preset = true }
        end
    end
    return list
end

SF.registerPresetChain("Default: One-Handed", SF.DEFAULT_CHAINS.onehanded)
SF.registerPresetChain("Default: Two-Handed", SF.DEFAULT_CHAINS.twohanded)
SF.registerPresetChain("Default: Knife", SF.DEFAULT_CHAINS.knife)
SF.registerPresetChain("Default: Spear", SF.DEFAULT_CHAINS.spear)
SF.registerPresetChain("Default: Heavy", SF.DEFAULT_CHAINS.heavy)

-- The kind of melee weapon an item is, as the game tells them apart (its swing animation and two-handedness):
-- "knife", "heavy", "spear", "twohanded" or "onehanded"; nil for anything that isn't a melee weapon.
function SF.weaponKind(item)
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
function SF.defaultChain(character, item)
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
function SF.heavyStyle(character)
    local style = SF.getAttackStyle and SF.getAttackStyle(character)
    if style and style.attacks.heavy then
        return style
    end
    return SF.itemStyles(character, character:getPrimaryHandItem(), function(s)
        return s.attacks ~= nil and s.attacks.heavy ~= nil
    end)[1]
end

-- Poses -----------------------------------------------------------------------------------------------------------
-- Three kinds, built the same way: guard poses (held while the Guard key is down), rest poses (held standing still
-- with a melee weapon, not aiming or guarding) and sneak poses (the same, sneaking). Each kind has its registry, the player's picks per item (choices[picks]),
-- and a style field naming its default pose for the items it accepts.

local poseKinds = {}

local function poseKey(item)
    if type(item) == "string" then
        return item
    end
    return item and item:getFullType() or nil
end

local function definePoseKind(Name, field, picks)
    local registry, order = {}, {}
    poseKinds[field] = registry
    local api = "StyleFramework.register" .. Name .. "Pose"

    SF["register" .. Name .. "Pose"] = function(definition)
        if type(definition) ~= "table" then
            error(api .. ": expected a table", 2)
        end
        checkId(Name .. "Pose", definition.id)
        checkGrip(Name .. "Pose", definition.grip)
        if registry[definition.id] then
            error(api .. ": a pose '" .. definition.id .. "' is already registered", 2)
        end
        local pose = copyOf(definition)
        pose.index = #order + 1
        pose.kind = field
        registry[pose.id] = pose
        order[#order + 1] = pose.id
        return pose
    end

    SF["get" .. Name .. "PoseInfo"] = function(id)
        return registry[id]
    end

    SF["get" .. Name .. "Poses"] = function()
        local list = {}
        for _, id in ipairs(order) do
            list[#list + 1] = registry[id]
        end
        return list
    end

    SF["set" .. Name .. "Pose"] = function(character, item, id)
        local key = poseKey(item)
        if not key then
            error("StyleFramework.set" .. Name .. "Pose: name the item", 2)
        end
        if id ~= nil and not registry[id] then
            error("StyleFramework.set" .. Name .. "Pose: no " .. field .. " pose '" .. tostring(id) .. "'", 2)
        end
        SF._choices(character)[picks][key] = id
    end

    -- The pose the player picked for the item, as stored (whether or not it's loaded), or nil.
    local function getPick(character, item)
        local key = poseKey(item)
        return key and SF._choices(character)[picks][key] or nil
    end
    SF["get" .. Name .. "Pick"] = getPick

    -- The default pose for the item: the style field of the first style that accepts it, if loaded.
    local function default(character, item)
        local style = SF.itemStyles(character, poseKey(item) or "empty", function(s)
            return type(s[field]) == "string" and registry[s[field]] ~= nil
        end)[1]
        return style and registry[style[field]] or nil
    end
    SF["default" .. Name .. "Pose"] = default

    -- The pose in use for the item (nil: none), and whether it's the player's pick.
    SF["get" .. Name .. "Pose"] = function(character, item)
        local picked = getPick(character, item)
        if picked and registry[picked] then
            return registry[picked], true
        end
        return default(character, item), false
    end
end

definePoseKind("Guard", "guard", "guards")
definePoseKind("Rest", "rest", "rests")
definePoseKind("Sneak", "sneak", "sneaks")
definePoseKind("Aim", "aim", "aims")

-- The grip the held item rests in (not aiming, not guarding): its sneak pose's while the character sneaks, else its
-- rest pose's, or nil (leave it as it is).
function SF.restGrip(character, item)
    local sneaking = character.isSneaking ~= nil and character:isSneaking()
    local pose = sneaking and SF.getSneakPose(character, item) or not sneaking and SF.getRestPose(character, item)
    return pose and pose.grip or nil
end

return SF
