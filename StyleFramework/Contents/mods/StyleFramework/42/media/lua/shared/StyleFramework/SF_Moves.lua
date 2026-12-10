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
--   SF.registerChainSource(id, fn)          -- a mod's own weapon swings the chain fn(character) gives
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
-- Saved chains, presets, the combo, default chains and heavies: SF_SavedChains.lua, which this file sets up.
local SavedChains = require "StyleFramework/SF_SavedChains"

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

-- Saved chains, presets, the combo, default chains and heavies (SF_SavedChains.lua: SF.saveChain, SF.getCombo,
-- SF.defaultChain, ...), with this file's chainShape and styleSteps.
SavedChains.setup(SF, { chainShape = chainShape, styleSteps = styleSteps })

-- Poses -----------------------------------------------------------------------------------------------------------
-- Three kinds, built the same way: guard poses (held while the Guard key is down), rest poses (held standing still
-- with a melee weapon, not aiming or guarding) and sneak poses (the same, sneaking). Each kind has its registry, the
-- player's picks per item (choices[picks]),
-- and a style field naming its default pose for the items it accepts.

local function poseKey(item)
    if type(item) == "string" then
        return item
    end
    return item and item:getFullType() or nil
end

local function definePoseKind(Name, field, picks)
    local registry, order = {}, {}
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
