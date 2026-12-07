-- Characterization tests of SF_Moves.lua's saved chains and what follows them (SF_SavedChains.lua): saving,
-- listing, renaming, deleting and using named chains, their modData shape and messages, the presets, the weapon
-- kinds, default chains, the combo and the step a swing plays. Loaded by tests/offline.lua (T: check, SF, Player,
-- Item). Each part uses a fresh player; what it patches on SF (trace, cleanChainName) is put back.

local check, SF, Player, Item

local MOVES = { "sf.1h_side", "sf.1h_side_b", "sf.1h_overhead", "sf.1h_uppercut" }

local function sameList(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
        return false
    end
    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end
    return true
end

-- The player's choices as kept in modData (SF_API.lua's "StyleFramework" key).
local function mine(p)
    return p:getModData().StyleFramework
end

local function cleanNames()
    check(SF.cleanChainName("  Opener  ") == "Opener", "moves: a chain name is trimmed")
    local none, why = SF.cleanChainName(5)
    check(none == nil and why == "a name is text", "moves: a name that isn't text says why")
    none, why = SF.cleanChainName("   ")
    check(none == nil and why == "a name can't be empty", "moves: an empty name says why")
    none, why = SF.cleanChainName(string.rep("n", SF.MAX_CHAIN_NAME + 1))
    check(none == nil and why == "a name is at most " .. SF.MAX_CHAIN_NAME .. " characters",
        "moves: a long name says why")
    check(SF.cleanChainName(string.rep("n", SF.MAX_CHAIN_NAME)) == string.rep("n", SF.MAX_CHAIN_NAME),
        "moves: a name at the limit is kept")
    check(SF.MAX_SAVED_CHAINS == 50 and SF.MAX_CHAIN_NAME == 40, "moves: the saved-chain limits")
end

local function saving()
    local p = Player(31)
    check(#SF.getSavedChains(p) == 0 and SF.getSavedChain(p, "x") == nil, "moves: no saved chains at first")
    check(type(mine(p).savedChains) == "table" and next(mine(p).savedChains) == nil,
        "moves: reading makes an empty choices.savedChains")
    local refs = { "sf.1h_side", "sf.2h_side" }
    check(SF.saveChain(p, " Opener ", refs) == "Opener", "moves: saveChain returns the name as kept")
    check(sameList(mine(p).savedChains.Opener, refs) and mine(p).savedChains.Opener ~= refs,
        "moves: modData keeps a copy of the refs under the name")
    refs[1] = "changed"
    check(SF.getSavedChain(p, "Opener")[1] == "sf.1h_side", "moves: the saved chain isn't the caller's list")
    SF.getSavedChain(p, "Opener")[1] = "changed"
    check(mine(p).savedChains.Opener[1] == "sf.1h_side", "moves: getSavedChain gives a copy")
    local none, why = SF.saveChain(p, "", MOVES)
    check(none == nil and why == "a name can't be empty", "moves: saving under no name says why")
    none, why = SF.saveChain(p, "x", {})
    check(none == nil and why == "a chain is 1 to " .. SF.maxChainLength() .. " moves", "moves: an empty chain")
    none, why = SF.saveChain(p, "x", { "a", 5 })
    check(none == nil and why == "a chain is 1 to " .. SF.maxChainLength() .. " moves", "moves: a non-text ref")
    check(SF.saveChain(p, "gone", { "gone.move" }) == "gone", "moves: a chain with unloaded moves can be saved")
    check(SF.getChainName(p) == nil and mine(p).chain == nil, "moves: saving doesn't use the chain")
end

local function listing()
    local p = Player(32)
    for _, name in ipairs({ "bravo", "Alpha", "alpha", "Charlie" }) do
        SF.saveChain(p, name, { "sf.1h_side" })
    end
    local names = {}
    for _, entry in ipairs(SF.getSavedChains(p)) do
        names[#names + 1] = entry.name
        check(sameList(entry.chain, { "sf.1h_side" }), "moves: a listed chain has its refs")
    end
    check(table.concat(names, ",") == "Alpha,alpha,bravo,Charlie", "moves: listed by name, case aside: "
        .. table.concat(names, ","))
    SF.getSavedChains(p)[1].chain[1] = "changed"
    check(mine(p).savedChains.Alpha[1] == "sf.1h_side", "moves: the list holds copies")
end

local function limit()
    local p = Player(33)
    for i = 1, SF.MAX_SAVED_CHAINS do
        SF.saveChain(p, "c" .. i, { "sf.1h_side" })
    end
    local none, why = SF.saveChain(p, "one more", { "sf.1h_side" })
    check(none == nil and why == "at most " .. SF.MAX_SAVED_CHAINS .. " saved chains", "moves: the count limit")
    check(SF.saveChain(p, "c1", { "sf.2h_side" }) == "c1", "moves: replacing a chain is allowed at the limit")
    check(mine(p).savedChains.c1[1] == "sf.2h_side", "moves: replacing changes the refs")
end

local function renaming()
    local p = Player(34)
    SF.saveChain(p, "a", { "sf.1h_side" })
    SF.saveChain(p, "b", { "sf.2h_side" })
    local none, why = SF.renameChain(p, "nope", "x")
    check(none == nil and why == "no saved chain 'nope'", "moves: renaming a missing chain says why")
    none, why = SF.renameChain(p, nil, "x")
    check(none == nil and why == "no saved chain 'nil'", "moves: renaming nil says why")
    none, why = SF.renameChain(p, "a", "  ")
    check(none == nil and why == "a name can't be empty", "moves: renaming to no name says why")
    none, why = SF.renameChain(p, "a", "b")
    check(none == nil and why == "a chain is already saved as 'b'", "moves: renaming to a taken name says why")
    check(SF.renameChain(p, "a", " a ") == "a" and mine(p).savedChains.a ~= nil, "moves: renaming to itself")
    SF.useSavedChain(p, "a")
    check(SF.renameChain(p, "a", "c") == "c" and mine(p).savedChains.a == nil and mine(p).savedChains.c[1] ==
        "sf.1h_side", "moves: renaming moves the refs")
    check(mine(p).chainName == "c" and SF.getChainName(p) == "c", "moves: renaming the one in use renames it")
    SF.renameChain(p, "b", "d")
    check(mine(p).chainName == "c", "moves: renaming another keeps the name in use")
end

local function deleting()
    local p = Player(35)
    SF.saveChain(p, "a", { "sf.1h_side" })
    SF.saveChain(p, "b", { "sf.2h_side" })
    SF.useSavedChain(p, "a")
    check(SF.deleteChain(p, "b") == true and SF.getChainName(p) == "a", "moves: deleting another keeps the name")
    check(SF.deleteChain(p, "a") == true and mine(p).chainName == nil, "moves: deleting the one in use drops its name")
    check(sameList(SF.getChain(p), { "sf.1h_side" }), "moves: the chain stays in use after its delete")
    check(SF.deleteChain(p, "a") == false and SF.deleteChain(p, nil) == false, "moves: deleting nothing is false")
end

local function using()
    local p = Player(36)
    local none, why = SF.useSavedChain(p, "nope")
    check(none == nil and why == "no saved chain 'nope'", "moves: using a missing chain says why")
    SF.saveChain(p, "gone", { "gone.move" })
    none, why = SF.useSavedChain(p, "gone")
    check(none == nil and type(why) == "string" and why:find("'gone.move' is neither a registered move", 1, true),
        "moves: using a chain with an unloaded move says why: " .. tostring(why))
    check(SF.getChainName(p) == nil and mine(p).chain == nil, "moves: a failed use changes nothing")
    SF.saveChain(p, "ok", MOVES)
    check(SF.useSavedChain(p, "ok") == true and sameList(SF.getChain(p), MOVES) and SF.getChainName(p) == "ok",
        "moves: using a chain sets it and its name")
    SF.saveChain(p, "ok", { "sf.2h_side" })
    check(sameList(SF.getChain(p), { "sf.2h_side" }) and SF.getChainName(p) == "ok",
        "moves: updating the one in use changes the chain in use")
    SF.saveChain(p, "ok", { "gone.move" })
    check(sameList(SF.getChain(p), { "sf.2h_side" }) and mine(p).chainName == nil,
        "moves: updating it with an unloaded move keeps the chain, drops the name")
    mine(p).chainName = "missing"
    check(SF.getChainName(p) == nil, "moves: a name with no saved chain isn't reported")
    SF.setChain(p, MOVES)
    check(mine(p).chainName == nil, "moves: setting the chain drops the name")
end

local function tracing()
    local p = Player(37)
    local trace, realPrint = SF.trace, print
    local printed = {}
    SF.trace = true
    print = function(s) printed[#printed + 1] = tostring(s) end
    SF.saveChain(p, "t", { "sf.1h_side" })
    SF.useSavedChain(p, "t")
    SF.trace, print = trace, realPrint
    check(printed[1] == "[StyleFramework] chain_saved name=t player=37" and
        printed[2] == "[StyleFramework] chain_used name=t player=37", "moves: trace lines: "
        .. tostring(printed[1]) .. " | " .. tostring(printed[2]))
end

-- Calls between the saved-chain functions go through SF, so a patch on SF is seen.
local function throughSF()
    local p = Player(38)
    local clean = SF.cleanChainName
    SF.cleanChainName = function() return nil, "patched" end
    local a, why = SF.saveChain(p, "x", { "sf.1h_side" })
    SF.cleanChainName = clean
    check(a == nil and why == "patched", "moves: saveChain calls SF.cleanChainName")
    local setChain = SF.setChain
    local seen
    SF.setChain = function(_, refs) seen = refs end
    SF.saveChain(p, "y", { "sf.1h_side" })
    SF.useSavedChain(p, "y")
    SF.setChain = setChain
    check(seen ~= nil and seen[1] == "sf.1h_side", "moves: useSavedChain calls SF.setChain")
end

local function presets()
    check(SF.registerPresetChain("", MOVES) == false and SF.registerPresetChain("x", {}) == false and
        SF.registerPresetChain(nil, MOVES) == false and SF.registerPresetChain("x", "a") == false,
        "moves: a preset needs a name and refs")
    local before = #SF.getPresetChains()
    check(SF.registerPresetChain("Default: One-Handed", SF.DEFAULT_CHAINS.onehanded) == true and
        #SF.getPresetChains() == before, "moves: registering a preset again replaces it in place")
    local list = SF.getPresetChains()
    check(list[1].name == "Default: One-Handed" and list[1].preset == true and
        sameList(list[1].chain, SF.DEFAULT_CHAINS.onehanded), "moves: presets listed in order, as copies")
    local names = {}
    for _, entry in ipairs(list) do names[#names + 1] = entry.name end
    check(table.concat(names, ",", 1, 5) == "Default: One-Handed,Default: Two-Handed,Default: Knife,Default: Spear,"
        .. "Default: Heavy", "moves: the built-in presets: " .. table.concat(names, ","))
    local got = SF.getPresetChain("Default: Knife")
    got[1] = "changed"
    check(SF.getPresetChain("Default: Knife")[1] == "sf.knife_stab", "moves: getPresetChain gives a copy")
    check(SF.getPresetChain(nil) == nil and SF.getPresetChain("nope") == nil, "moves: no such preset is nil")
    check(SF.DEFAULT_CHAINS.spear[1] == "sf.spear_thrust" and #SF.DEFAULT_CHAINS.heavy == 4,
        "moves: the default chains")
end

local function kinds()
    local function weapon(fields)
        local item = Item("TMoves.Thing", { weapon = true, twoHand = fields.twoHand, ranged = fields.ranged })
        item.getSwingAnim = fields.swing and function() return fields.swing end or nil
        return item
    end
    check(SF.isMeleeWeapon(weapon({})) and not SF.isMeleeWeapon(weapon({ ranged = true })) and
        not SF.isMeleeWeapon(nil) and not SF.isMeleeWeapon(Item("TMoves.Rock")), "moves: what a melee weapon is")
    check(SF.weaponKind(weapon({ swing = "Stab" })) == "knife" and SF.weaponKind(weapon({ swing = "Heavy" })) ==
        "heavy" and SF.weaponKind(weapon({ swing = "Spear" })) == "spear" and
        SF.weaponKind(weapon({ twoHand = true })) == "twohanded" and SF.weaponKind(weapon({})) == "onehanded" and
        SF.weaponKind(weapon({ ranged = true })) == nil, "moves: weapon kinds")
    local p = Player(39)
    local length = SF.newChainLength()
    local chain = SF.defaultChain(p, weapon({ swing = "Spear" }))
    check(#chain == length and chain[1] == "sf.spear_thrust", "moves: a default chain from the kind's swings")
    check(SF.defaultChain(p, Item("TMoves.Rock")) == nil, "moves: no default chain for a non-weapon")
    check(#SF.itemStyles(p, "TMoves.Thing") == 0 and SF.heavyStyle(p) == nil, "moves: no style takes it")
end

local function combo()
    local p = Player(40)
    local club = Item("TMoves.Club", { weapon = true })
    check(SF.getCombo(p) == nil, "moves: no combo with empty hands and no chain")
    p:hold(club)
    SF.setChain(p, MOVES)
    local steps, source = SF.getCombo(p)
    check(source == "player" and #steps == #MOVES and steps[1].ref == "sf.1h_side",
        "moves: a melee weapon swings the player's chain")
    mine(p).chain = { "sf.1h_side", "gone.move" }
    check(SF.getCombo(p) == nil, "moves: a chain with an unloaded move isn't the combo")
    check(SF.stepMove(p, nil) == "" and SF.stepMove(p, { move = "sf.1h_side" }) == "sf.1h_side" and
        SF.stepMove(p, { move = "cut", style = "tmoves.none" }) == "", "moves: the move a step plays")
    SF.setChain(p, nil)
end

return function(T)
    check, SF, Player, Item = T.check, T.SF, T.Player, T.Item
    cleanNames()
    saving()
    listing()
    limit()
    renaming()
    deleting()
    using()
    tracing()
    throughSF()
    presets()
    kinds()
    combo()
end
