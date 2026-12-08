-- Characterization tests for the chain editor (SF_ChainEditor.lua): createChildren, onSavedPicked, render and
-- onJoypadDown, pinned as traces (the widgets made, in order, with their boxes, titles, tooltips and handlers; the
-- API calls; the text drawn) against the stubbed UI classes tests/test_03_moves.lua puts in place. The framework's
-- API, the preview, the player and the halo are faked here for the length of each run and put back afterwards.

local check, SFChainEditor, SFMovePreview, SF
local log, state = {}, {}

local function rec(line) log[#log + 1] = line end

local function refs(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = tostring(v) end
    return table.concat(out, ",")
end

local function copy(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

-- Sets tbl's fields to values while body runs, then puts the old ones back, rethrowing any error.
local function swapped(tbl, values, body)
    local saved = {}
    for k, v in pairs(values) do
        saved[k] = { rawget(tbl, k) }
        rawset(tbl, k, v)
    end
    local ok, err = pcall(body)
    for k, s in pairs(saved) do rawset(tbl, k, s[1]) end
    if not ok then error(err, 0) end
end

local MOVES = {
    { ref = "m.a", name = "UI_A", group = "UI_G1", clip = "ClipA", grip = "two" },
    { ref = "m.b", name = "Bee", group = "UI_G1", grip = "one" },
    { ref = "m.c", name = "Cee", group = "", clip = "ClipC" },
}
local POSES = { { id = "p.g", name = "Guard1", group = "UI_PG", clip = "ClipG", grip = "two" } }

local function savedEntry(name)
    for _, e in ipairs(state.saved) do if e.name == name then return e end end
    return nil
end

local function presetEntry(name)
    for _, e in ipairs(state.presets) do if e.name == name and e.moves then return e end end
    return nil
end

local function chainFakes()
    return {
        chainMoves = function() return MOVES end,
        getChain = function() return copy(state.chain) end,
        maxChainLength = function() return 8 end,
        getChainName = function() return state.chainName end,
        getSavedChains = function() return state.saved end,
        getSavedChain = function(_, name) local e = savedEntry(name) return e and copy(e.moves) end,
        getPresetChains = function() return state.presets end,
        getPresetChain = function(name) local e = presetEntry(name) return e and copy(e.moves) end,
        useSavedChain = function(_, name) rec("useSavedChain " .. name) return name ~= "Broken" end,
        setChain = function(_, c)
            rec("setChain " .. refs(c))
            if state.setChainFails then error("bad chain") end
        end,
    }
end

local function moreFakes(f)
    f.getGuardPoses = function() return POSES end
    f.getGuardPose = function(_, item) rec("getGuardPose " .. tostring(item)) return POSES[1] end
    f.getTechniqueChain = function(_, id) rec("getTechniqueChain " .. id) return { "m.c", "m.a" } end
    f.setTechniqueChain = function(_, id, c)
        rec("setTechniqueChain " .. id .. " " .. refs(c))
        return state.techOk
    end
    f.getAbility = function(id) return id == "t1" and { name = "UI_TechName" } or nil end
    return f
end

local function fakePreview(_, x, y, w, h)
    rec("preview:new " .. table.concat({ x, y, w, h }, ","))
    local pv = { x = x, y = y, width = w, height = h }
    function pv.initialise() rec("preview:initialise") end
    function pv.setup(_, player) rec("preview:setup " .. tostring(player and player.name)) end
    function pv.play(_, clip) rec("preview:play " .. tostring(clip)) end
    return pv
end

local function handlerName(fn)
    if fn == nil then return "nil" end
    for k, v in pairs(SFChainEditor) do
        if v == fn then return k end
    end
    return "?"
end

local function describeChild(c)
    local box = table.concat({ c.x, c.y, c.width, c.height }, ",")
    if c.items then
        local rows = {}
        for i, it in ipairs(c.items) do
            rows[i] = it.text .. (it.item.heading and "#" or ("=" .. it.item.move.id))
        end
        return "list " .. box .. " ih=" .. tostring(c.itemheight) .. " font=" .. tostring(c.font) .. " border=" ..
            tostring(c.drawBorder) .. " draw=" .. handlerName(c.doDrawItem) .. " down=" ..
            handlerName(c.onmousedown) .. " rows=" .. table.concat(rows, "|")
    elseif c.options then
        return "combo " .. box .. " [" .. table.concat(c.options, "|") .. "] sel=" .. tostring(c.selected)
    elseif c.title ~= nil then
        return "button " .. box .. " '" .. c.title .. "' tip=" .. tostring(c.tooltip) .. " on=" ..
            handlerName(c.onclick) .. " in=" .. tostring(c.internal) .. " en=" .. tostring(c.enabled) ..
            " vis=" .. tostring(c.visible)
    end
    return "preview " .. box
end

local NAMED = { "addButton", "removeButton", "saveButton", "ownButton", "cancelButton", "updateButton",
    "saveAsButton", "renameButton", "deleteButton", "savedCombo", "list", "preview" }

local function childIndex(ed, child)
    for i, c in ipairs(ed.children) do if c == child then return tostring(i) end end
    return child == nil and "-" or "?"
end

local function describeEditor(ed)
    local lines = {}
    for i, c in ipairs(ed.children) do lines[#lines + 1] = i .. ": " .. describeChild(c) end
    local named = {}
    for _, k in ipairs(NAMED) do named[#named + 1] = k .. "=" .. childIndex(ed, ed[k]) end
    local slots = {}
    for i, b in ipairs(ed.slotButtons or {}) do slots[i] = childIndex(ed, b) end
    lines[#lines + 1] = table.concat(named, " ") .. " slots=" .. table.concat(slots, ",")
    lines[#lines + 1] = "chain=" .. refs(ed.chain) .. " slot=" .. ed.slot .. " top=" .. ed.top .. " slotsTop=" ..
        tostring(ed.slotsTop) .. " slotsBottom=" .. tostring(ed.slotsBottom) .. " count=" .. tostring(ed.countX) ..
        "," .. tostring(ed.countY) .. " previewY=" .. tostring(ed.previewY) .. " previewMove=" ..
        tostring(ed.previewMove) .. " savedName=" .. tostring(ed.techniqueSavedName)
    return lines
end

-- Runs body with the fakes in place: the API, the preview class, the player and the halo.
local function withFakes(body)
    swapped(SF, moreFakes(chainFakes()), function()
        swapped(SFMovePreview, { new = fakePreview }, function()
            swapped(_G, {
                getSpecificPlayer = function() return state.player end,
                HaloTextHelper = { addBadText = function(_, text) rec("halo " .. text) end },
                Joypad = { AButton = "A", BButton = "B", YButton = "Y", LBumper = "LB", RBumper = "RB" },
            }, body)
        end)
    end)
end

local function reset()
    log = {}
    local player = { name = "fake" }
    function player.isDead() return false end
    function player.getPrimaryHandItem() return nil end
    state.player = player
    state.chain = { "m.a", "m.b", "m.c" }
    state.chainName = nil
    state.saved = { { name = "Mine", moves = { "m.c", "m.c" } }, { name = "Broken", moves = { "m.x" } } }
    state.presets = { { name = "Preset1", moves = { "m.a" } }, { name = "PresetGone" }, { name = "Mine" } }
    state.techOk, state.setChainFails = true, false
end

local function build(options)
    local ed = SFChainEditor:new(0, 0, 0, options, function() rec("onDone") end)
    ed:initialise()
    ed:createChildren()
    return ed
end

-- The goldens (tests/chain_editor_golden.txt), by trace name: each a "== <name>" line, then its lines.
local GOLDEN = {}

local function loadGoldens(path)
    local name
    for line in io.lines(path) do
        local header = line:match("^== (.*)$")
        if header then
            name = header
            GOLDEN[name] = {}
        elseif name then
            local lines = GOLDEN[name]
            lines[#lines + 1] = line
        end
    end
end

-- Compares a trace with its golden, line by line, naming the first difference.
-- SF_DUMP_GOLDEN=1 lua5.1 tests/offline.lua writes each trace out, to (re)write the goldens from.
local function same(name, actual)
    if os.getenv("SF_DUMP_GOLDEN") then io.write("== " .. name .. "\n" .. table.concat(actual, "\n") .. "\n") end
    local want = GOLDEN[name] or {}
    check(#want > 0, "chain editor: a golden for " .. name)
    for i = 1, math.max(#want, #actual) do
        if actual[i] ~= want[i] then
            check(false, "chain editor: " .. name .. " trace line " .. i .. " is '" .. tostring(actual[i]) ..
                "', expected '" .. tostring(want[i]) .. "'")
            return
        end
    end
    check(true, "chain editor: " .. name .. " trace")
end

local function append(out, lines)
    for _, l in ipairs(lines) do out[#out + 1] = l end
end

local function createTraces()
    for _, opts in ipairs({ { mode = "chain" }, { mode = "guard", item = "Base.Katana", itemName = "Katana" },
            { mode = "technique", ability = "t1" } }) do
        reset()
        state.chainName = "Mine"
        local ed = build(opts)
        local out = copy(log)
        append(out, describeEditor(ed))
        same("createChildren " .. opts.mode, out)
    end
    reset()
    state.chain = { "m.a", "m.b", "m.c", "m.a", "m.b", "m.c", "m.a", "m.b", "m.c" }
    state.saved, state.presets = {}, {}
    local ed = build({ mode = "chain" })
    local out = copy(log)
    append(out, describeEditor(ed))
    same("createChildren long chain, nothing saved", out)
end

-- The saved-chains row after a pick: the chain, the selection, the list and its buttons.
local function savedState(ed)
    local c = ed.savedCombo
    return "chain=" .. refs(ed.chain) .. " slot=" .. ed.slot .. " top=" .. ed.top .. " savedName=" ..
        tostring(ed.techniqueSavedName) .. " [" .. table.concat(c.options, "|") .. "] sel=" .. c.selected ..
        " upd=" .. tostring(ed.updateButton.enabled) .. " ren=" .. tostring(ed.renameButton.enabled) .. " del=" ..
        tostring(ed.deleteButton.enabled) .. " as=" .. tostring(ed.saveAsButton.enabled)
end

-- pick: a name to select first (or false: the first entry), then onSavedPicked, its trace a line.
local function picked(out, ed, label, pick)
    log = {}
    if pick then ed.savedCombo:select(pick) else ed.savedCombo.selected = 1 end
    ed:onSavedPicked()
    out[#out + 1] = label .. ": " .. table.concat(log, "; ") .. " => " .. savedState(ed)
end

local function savedPickedTraces()
    reset()
    local out = {}
    local ed = build({ mode = "chain" })
    picked(out, ed, "unsaved entry", false)
    picked(out, ed, "saved", "Mine")
    picked(out, ed, "broken", "Broken")
    picked(out, ed, "preset", "Preset1")
    picked(out, ed, "preset gone", "PresetGone")
    state.setChainFails = true
    picked(out, ed, "preset refused", "Preset1")
    state.setChainFails = false
    state.player = nil
    picked(out, ed, "no player", "Mine")
    reset()
    ed = build({ mode = "technique", ability = "t1" })
    picked(out, ed, "technique saved", "Mine")
    picked(out, ed, "technique preset", "Preset1")
    picked(out, ed, "technique preset gone", "PresetGone")
    state.techOk = false
    picked(out, ed, "technique refused", "Mine")
    picked(out, ed, "technique preset refused", "Preset1")
    same("onSavedPicked", out)
end

-- render: every text drawn, where, in which colour and font.
local function rendered(out, ed, label)
    local drawn = {}
    -- (text, x, y, r, g, b, a, font)
    local function draw(_, ...)
        local args = { ... }
        for i = 1, select("#", ...) do args[i] = tostring(args[i]) end
        drawn[#drawn + 1] = table.concat(args, "/")
    end
    ed.drawText, ed.drawTextCentre = draw, draw
    ed:render()
    out[#out + 1] = label .. ": " .. table.concat(drawn, " | ")
end

local function renderTraces()
    reset()
    local out = {}
    local ed = build({ mode = "chain" })
    rendered(out, ed, "chain, a move with a clip")
    ed:showMove("m.b")
    rendered(out, ed, "chain, a move without one")
    ed:showMove("m.zzz")
    rendered(out, ed, "chain, an unknown move")
    ed:showMove(nil)
    rendered(out, ed, "chain, no move")
    ed.preview = nil
    rendered(out, ed, "chain, no preview")
    ed = build({ mode = "guard", item = "Base.Katana", itemName = "Katana" })
    rendered(out, ed, "guard, named item")
    ed.itemName = nil
    rendered(out, ed, "guard, unnamed item")
    ed = build({ mode = "technique", ability = "t1" })
    rendered(out, ed, "technique, known ability")
    ed = build({ mode = "technique", ability = "t9" })
    rendered(out, ed, "technique, unknown ability")
    same("render", out)
end

-- onJoypadDown: what each button does, the editor's state after it.
local function pressed(out, ed, label, button)
    log = {}
    ed:onJoypadDown(button, "jd")
    out[#out + 1] = label .. ": " .. table.concat(log, "; ") .. " => chain=" .. refs(ed.chain) .. " slot=" ..
        ed.slot .. " sel=" .. tostring(ed.list.selected)
end

local function joypadRun(out)
    local ed = build({ mode = "chain" })
    ed.finish = function() rec("finish") end
    pressed(out, ed, "B", "B")
    pressed(out, ed, "Y, nothing selected", "Y")
    ed.list.selected = 2
    pressed(out, ed, "Y, a move", "Y")
    ed.list.selected = 1
    pressed(out, ed, "Y, a heading", "Y")
    pressed(out, ed, "LB", "LB")
    pressed(out, ed, "LB again", "LB")
    pressed(out, ed, "RB", "RB")
    pressed(out, ed, "A", "A")
    ed.chain = { "m.a" }
    ed.slot = 1
    pressed(out, ed, "LB, one swing", "LB")
    ed = build({ mode = "guard", item = "Base.Katana" })
    pressed(out, ed, "guard RB", "RB")
    local joypad = Joypad
    Joypad = nil
    pressed(out, ed, "no Joypad, B", "B")
    Joypad = joypad
end

local function joypadTraces()
    reset()
    local out = {}
    swapped(ISPanelJoypad, { onJoypadDown = function(_, button, jd) rec("base " .. button .. " " .. jd) end },
        function() joypadRun(out) end)
    swapped(ISPanelJoypad, { onJoypadDown = false }, function()
        local ed = build({ mode = "guard", item = "Base.Katana" })
        pressed(out, ed, "no base handler", "A")
    end)
    same("onJoypadDown", out)
end

return function(T)
    check, SF = T.check, T.SF
    loadGoldens(T.here .. "/tests/chain_editor_golden.txt")
    SFChainEditor = require "StyleFramework/SF_ChainEditor"
    SFMovePreview = require "StyleFramework/SF_MovePreview"
    withFakes(function()
        createTraces()
        savedPickedTraces()
        renderTraces()
        joypadTraces()
    end)
end
