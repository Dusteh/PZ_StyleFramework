-- Characterization of SF.registerStyle / SF.acceptItems validation (SF_StyleValidate.lua): the specs accepted and
-- every rejection message, byte for byte (they're user-facing).

local check, SF

local P = "StyleFramework.registerStyle"
local ITEMS = { "Base.SFValItem" }

local function def(fields)
    local d = { slot = "both", items = ITEMS }
    for k, v in pairs(fields) do d[k] = v end
    return d
end

local function atk(fields)
    local a = { combo = { "a1", "a2" } }
    for k, v in pairs(fields) do a[k] = v end
    return a
end

-- Registers d, expecting the exact error message.
local function refused(d, expected, label)
    local ok, err = pcall(SF.registerStyle, d)
    check(not ok and err == expected, "validate: " .. label .. " -> " .. expected .. " (got " .. tostring(err) .. ")")
end

local function accepted(d, label)
    local ok, err = pcall(SF.registerStyle, d)
    check(ok and type(err) == "table" and SF.getStyle(d.id) == err, "validate: accepts " .. label .. ": "
        .. tostring(err))
    return ok and err or nil
end

local function definitionRejections()
    refused("x", P .. ": expected a table", "a non-table")
    refused(def({}), P .. ": id must be a non-empty string", "no id")
    refused(def({ id = "" }), P .. ": id must be a non-empty string", "an empty id")
    refused(def({ id = 5 }), P .. ": id must be a non-empty string", "a number id")
    accepted(def({ id = "val_dup" }), "a plain style")
    refused(def({ id = "val_dup" }), P .. ": a style 'val_dup' is already registered", "a duplicate id")
    refused(def({ id = "v1", slot = "left" }), P .. "(v1): slot must be \"primary\", \"secondary\" or \"both\"",
        "a bad slot")
    refused({ id = "v1", items = ITEMS }, P .. "(v1): slot must be \"primary\", \"secondary\" or "
        .. "\"both\"", "no slot")
    for _, field in ipairs({ "matches", "known", "onActivate", "onDeactivate" }) do
        refused(def({ id = "v1", [field] = 1 }), P .. "(v1): " .. field .. " must be a function", "non-fn " .. field)
    end
    refused(def({ id = "v1", matches = 1, priority = "x" }), P .. "(v1): matches must be a function",
        "function fields checked before priority")
    refused(def({ id = "v1", priority = "high" }), P .. "(v1): priority must be a number", "a string priority")
    refused(def({ id = "v1", item = "Base.Katana" }), P .. "(v1): `item` is replaced by `items`, a list of full "
        .. "types (or \"empty\")", "the old item field")
end

local function itemRejections()
    local listMsg = "items must be a non-empty list of full types (\"Base.Katana\") or \"empty\""
    refused(def({ id = "v2", items = false }), P .. "(v2): " .. listMsg, "no items")
    refused(def({ id = "v2", items = {} }), P .. "(v2): " .. listMsg, "empty items")
    refused(def({ id = "v2", items = "Base.Katana" }), P .. "(v2): " .. listMsg, "a string items")
    refused(def({ id = "v2", items = { "Base.Katana", "Katana" } }),
        P .. "(v2): items[2] must be a full type (\"Module.Type\") or \"empty\", not Katana", "a bare type")
    refused(def({ id = "v2", items = { "A.B.C" } }),
        P .. "(v2): items[1] must be a full type (\"Module.Type\") or \"empty\", not A.B.C", "a dotted type")
    refused(def({ id = "v2", items = { "Base.Ka tana" } }),
        P .. "(v2): items[1] must be a full type (\"Module.Type\") or \"empty\", not Base.Ka tana", "a spaced type")
    refused(def({ id = "v2", items = { 7 } }),
        P .. "(v2): items[1] must be a full type (\"Module.Type\") or \"empty\", not 7", "a number item")
    local ok, err = pcall(SF.acceptItems, "", { "Base.Katana" })
    check(not ok and err == "StyleFramework.acceptItems: expected a style id", "validate: acceptItems needs an id")
    ok, err = pcall(SF.acceptItems, "val_dup", { "nope" })
    check(not ok and err == "StyleFramework.acceptItems(val_dup): items[1] must be a full type (\"Module.Type\") or "
        .. "\"empty\", not nope", "validate: acceptItems checks items: " .. tostring(err))
    ok, err = pcall(SF.acceptItems, "val_dup", {})
    check(not ok and err == "StyleFramework.acceptItems(val_dup): items must be a non-empty list of full types "
        .. "(\"Base.Katana\") or \"empty\"", "validate: acceptItems refuses an empty list")
end

local MOVE = " must be a move name (letters, digits, _)"
local function attackRejections()
    local function bad(a, msg, label, slot)
        refused(def({ id = "v3", attacks = a, slot = slot }), P .. "(v3): " .. msg, label)
    end
    bad("x", "attacks must be a table", "a string attacks")
    bad(atk({}), "attacks are for the attacking hand: slot \"primary\" or \"both\"", "secondary attacks", "secondary")
    bad(atk({ speed = 1 }), "attacks has an unknown field 'speed'", "an unknown field")
    bad(atk({ customChain = 1 }), "attacks.customChain must be true or false", "a non-boolean customChain")
    bad(atk({ clips = "x" }), "attacks.clips must be a table of move name = clip name", "string clips")
    bad(atk({ clips = { a1 = "" } }), "attacks.clips must be a table of move name = clip name", "an empty clip")
    bad(atk({ clips = { a1 = 3 } }), "attacks.clips must be a table of move name = clip name", "a number clip")
    bad(atk({ clips = { "c" } }), "attacks.clips must be a table of move name = clip name", "a list clips")
    bad({}, "attacks.combo must be a non-empty list of move names", "no combo")
    bad({ combo = {} }, "attacks.combo must be a non-empty list of move names", "an empty combo")
    bad({ combo = { "a1", "bad-move" } }, "attacks.combo[2]" .. MOVE, "a bad combo move")
    bad({ combo = { 4 } }, "attacks.combo[1]" .. MOVE, "a number combo move")
    bad(atk({ window = -1 }), "attacks.window must be a number of seconds", "a negative window")
    bad(atk({ window = "1" }), "attacks.window must be a number of seconds", "a string window")
    bad(atk({ onSwing = true }), "attacks.onSwing must be a function", "a non-function onSwing")
    bad(atk({ speed = 1, combo = {} }), "attacks has an unknown field 'speed'", "unknown fields checked first")
    bad({ combo = {}, customChain = 1 }, "attacks.customChain must be true or false", "customChain before combo")
end

local function heavyRejections()
    local function bad(h, msg, label)
        refused(def({ id = "v4", attacks = atk({ heavy = h }) }), P .. "(v4): " .. msg, label)
    end
    bad("x", "attacks.heavy must be { move = name } or { combo = { names } }, with endurance and fatigue", "string")
    local one = "attacks.heavy needs exactly one of move (a name) or combo (a list of names)"
    bad({}, one, "neither move nor combo")
    bad({ move = "h", combo = { "h" } }, one, "both move and combo")
    bad({ move = "b-d" }, "attacks.heavy.move" .. MOVE, "a bad heavy move")
    bad({ move = 3 }, "attacks.heavy.move" .. MOVE, "a number heavy move")
    bad({ combo = "h" }, "attacks.heavy.combo must be a non-empty list of move names", "a string heavy combo")
    bad({ combo = {} }, "attacks.heavy.combo must be a non-empty list of move names", "an empty heavy combo")
    bad({ combo = { "h", "x y" } }, "attacks.heavy.combo[2]" .. MOVE, "a bad heavy combo move")
    bad({ move = "h", speed = 1 }, "attacks.heavy has an unknown field 'speed'", "an unknown heavy field")
    bad({ move = "h", endurance = 2 }, "attacks.heavy.endurance must be a number from 0 to 1", "endurance > 1")
    bad({ move = "h", fatigue = -0.1 }, "attacks.heavy.fatigue must be a number from 0 to 1", "fatigue < 0")
    bad({ move = "h", fatigue = "1" }, "attacks.heavy.fatigue must be a number from 0 to 1", "a string fatigue")
end

local function laterRejections()
    local ok, err = pcall(SF.registerStyle, def({ id = "v5", match = 42 }))
    check(not ok and type(err) == "string" and err:find(P .. "(v5): ", 1, true) == 1,
        "validate: a bad match is refused with the id prefix: " .. tostring(err))
    check(SF.getStyle("v1") == nil and SF.getStyle("v2") == nil and SF.getStyle("v3") == nil
        and SF.getStyle("v4") == nil and SF.getStyle("v5") == nil, "validate: refused styles aren't registered")
end

local function acceptedSpecs()
    local fn = function() end
    local s = accepted(def({ id = "val_full", slot = "primary", priority = -50, name = "Full", matches = fn,
        known = fn, onActivate = fn, onDeactivate = fn,
        attacks = { combo = { "a1", "A_2" }, window = 0, customChain = false, onSwing = fn, clips = { a1 = "c1" },
            heavy = { move = "h1", endurance = 0, fatigue = 1 } } }), "a full primary style")
    check(s ~= nil and s.name == "Full" and s.priority == -50 and s.items == nil and s.accepts["Base.SFValItem"],
        "validate: a registered style keeps its fields, items become accepts")
    s = accepted(def({ id = "val_heavycombo", attacks = { combo = { "a" }, heavy = { combo = { "h1", "h2" } } } }),
        "a heavy combo")
    check(s ~= nil and s.name == "val_heavycombo" and s.priority == 0, "validate: name and priority default")
    accepted(def({ id = "val_empty", slot = "secondary", items = { "empty" }, priority = -60 }),
        "an empty-hand secondary style")
    accepted(def({ id = "val_match", match = { twoHanded = true }, priority = -60 }), "a style with a match")
end

local function take(T)
    check, SF = T.check, T.SF
    assert(type(check) == "function" and type(SF) == "table", "test_api_validate: needs T.check and T.SF")
end

return function(T)
    take(T)
    definitionRejections()
    itemRejections()
    attackRejections()
    heavyRejections()
    laterRejections()
    acceptedSpecs()
end
