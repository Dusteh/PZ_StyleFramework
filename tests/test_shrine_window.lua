-- Characterization tests of SF_ShrineUI.lua's SFShrineWindow:refreshPicker and :prerender (rows, button titles,
-- payload, and every drawText call with its arguments, against stubbed UI classes). Moved from
-- tests/test_client_input.lua. The file is run fresh with loadfile; the globals, SF fields and events it touches are
-- put back afterwards.

local check, SF, here

-- The values and their count, so a trailing nil shows up.
local function pack(...)
    return { n = select("#", ...), ... }
end

local function show(v)
    return type(v) == "number" and string.format("%.3f", v) or tostring(v)
end

-- Saves the named fields of t, returning a function that puts them back.
local function saver(t, names)
    local was = {}
    for _, k in ipairs(names) do was[k] = rawget(t, k) end
    return function()
        for _, k in ipairs(names) do rawset(t, k, was[k]) end
    end
end

-- Runs a client file fresh, then drops the event handlers it added (returning them by event name).
local function runClient(file, events)
    local before = {}
    for _, name in ipairs(events) do before[name] = #Events[name].fns end
    local chunk = assert(loadfile(here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/"
        .. file))
    chunk()
    local added = {}
    for _, name in ipairs(events) do
        local fns = Events[name].fns
        added[name] = {}
        for i = before[name] + 1, #fns do added[name][#added[name] + 1] = fns[i] end
        for i = #fns, before[name] + 1, -1 do table.remove(fns, i) end
    end
    return added
end

-- SF_ShrineUI.lua: SFShrineWindow:refreshPicker and :prerender ---------------------------------------------------

local SHRINE_GLOBALS = { "SFShrineTimedAction", "SFShrineWindow", "ISBaseTimedAction", "ISCollapsableWindow",
    "ISButton", "ISScrollingListBox", "UIFont", "getTextOrNull" }
local SHRINE_PRELOAD = { "ISUI/ISCollapsableWindow", "ISUI/ISButton", "ISUI/ISScrollingListBox",
    "TimedActions/ISBaseTimedAction" }
local SHRINE_EVENTS = { "OnServerCommand", "OnFillWorldObjectContextMenu", "OnKeyPressed" }

local function shrineStubs()
    local function Base()
        local b = {}
        function b:derive(_) local c = setmetatable({}, { __index = b }); c.__index = c; return c end
        return b
    end
    ISBaseTimedAction = Base()
    ISCollapsableWindow = Base()
    ISCollapsableWindow.prerender = function(win) win.calls[#win.calls + 1] = "base.prerender" end
    UIFont = { Small = "S", Medium = "M" }
end

local function fakeWindow(act, player)
    local win = setmetatable({ calls = {}, currentAction = act, player = player, height = 380,
        shrineDef = { id = "sh", colour = nil }, shrineObj = "OBJ" }, SFShrineWindow)
    win.pickerList = { items = {}, selected = -1 }
    function win.pickerList:clear() self.items = {}; win.calls[#win.calls + 1] = "clear" end
    function win.pickerList:addItem(text, item)
        self.items[#self.items + 1] = { text = text, item = item }
        win.calls[#win.calls + 1] = "add(" .. tostring(text) .. ")"
    end
    function win.pickerList:setVisible(v) win.calls[#win.calls + 1] = "visible(" .. tostring(v) .. ")" end
    win.execBtn = { setTitle = function(_, t) win.calls[#win.calls + 1] = "title(" .. tostring(t) .. ")" end }
    function win:titleBarHeight() return 20 end
    function win:drawText(...)
        local args = {}
        for _, v in ipairs({ ... }) do args[#args + 1] = show(v) end
        self.calls[#self.calls + 1] = "text(" .. table.concat(args, ",") .. ")"
    end
    return win
end

local function named(name)
    return { getDisplayName = function() return name end, getFullType = function() return "Base." .. name end }
end

local function typed(full)
    return { getFullType = function() return full end }
end

local function inventory(list)
    local items = { size = function() return #list end, get = function(_, i) return list[i + 1] end }
    return { getInventory = function() return { getItems = function() return items end } end }
end

local function refresh(win)
    local r = pack(win:refreshPicker())
    check(r.n == 0, "shrine refreshPicker: returns nothing")
    return table.concat(win.calls, "|")
end

local function testRefreshItems()
    local a, b, c = named("Gem"), typed("Base.Rock"), named("Junk")
    local player = inventory({ a, b, c })
    local act = { kind = "item", accepts = function(item, p) return item ~= c and p == player end }
    local win = fakeWindow(act, player)
    win.selectedPayload = "old"
    local got = refresh(win)
    check(got == "clear|visible(true)|add(Gem)|add(Base.Rock)|title(Channel (10s))" and win.selectedPayload == a
        and win.pickerList.selected == 1, "shrine refreshPicker: item rows, first picked (" .. got .. ")")
    act.accepts, act.castSeconds, act.buttonLabel = nil, 3, nil
    win = fakeWindow(act, player)
    got = refresh(win)
    check(got == "clear|visible(true)|add(Gem)|add(Base.Rock)|add(Junk)|title(Channel (3s))",
        "shrine refreshPicker: no accepts takes every item (" .. got .. ")")
    act.buttonLabel = "Offer"
    win = fakeWindow(act, inventory({}))
    win.selectedPayload = "old"
    got = refresh(win)
    check(got == "clear|visible(true)|title(Offer)" and win.selectedPayload == nil and win.pickerList.selected == -1,
        "shrine refreshPicker: empty inventory picks nothing (" .. got .. ")")
    win = fakeWindow(act, nil)
    check(refresh(win) == "clear|visible(true)|title(Offer)", "shrine refreshPicker: no player, no rows")
    win = fakeWindow(act, { getInventory = function() return {} end })
    check(refresh(win) == "clear|visible(true)|title(Offer)", "shrine refreshPicker: inventory without getItems")
end

local function testRefreshOthers()
    local player = {}
    local t1, t2 = { label = "Bob (NPC)", name = "Bob" }, { name = "Ann" }
    local act = { kind = "character", targets = function(p, obj) return p == player and obj == "OBJ" and
        { t1, t2 } or {} end }
    local win = fakeWindow(act, player)
    local got = refresh(win)
    check(got == "clear|visible(true)|add(Bob (NPC))|add(Ann)|title(Summon)" and win.selectedPayload == t1
        and win.pickerList.selected == 1, "shrine refreshPicker: character rows from act.targets (" .. got .. ")")
    local was = SF.listSummonTargets
    SF.listSummonTargets = function(p) return p == player and { t2 } or nil end
    act.targets, act.buttonLabel = nil, "Call"
    win = fakeWindow(act, player)
    got = refresh(win)
    check(got == "clear|visible(true)|add(Ann)|title(Call)" and win.selectedPayload == t2,
        "shrine refreshPicker: character rows from SF.listSummonTargets (" .. got .. ")")
    SF.listSummonTargets = function() return nil end
    win = fakeWindow(act, player)
    win.selectedPayload = "old"
    got = refresh(win)
    check(got == "clear|visible(true)|title(Call)" and win.selectedPayload == nil,
        "shrine refreshPicker: no targets (" .. got .. ")")
    SF.listSummonTargets = was
    win = fakeWindow({ kind = "instant" }, player)
    check(refresh(win) == "clear|visible(false)|title(Activate)", "shrine refreshPicker: instant hides the picker")
    win = fakeWindow({ buttonLabel = "Go" }, player)
    check(refresh(win) == "clear|visible(false)|title(Go)", "shrine refreshPicker: instant with its label")
    win = fakeWindow(nil, player)
    win.selectedPayload = "old"
    check(refresh(win) == "clear" and win.selectedPayload == nil, "shrine refreshPicker: no action just clears")
end

local function render(win)
    win.calls = {}
    local r = pack(win:prerender())
    check(r.n == 0, "shrine prerender: returns nothing")
    return table.concat(win.calls, "|")
end

local function testPrerender()
    local win = fakeWindow(nil, {})
    check(render(win) == "base.prerender", "shrine prerender: nothing to draw")
    win.statusMsg, win.statusOk = "Done", true
    check(render(win) == "base.prerender|text(Done,12.000,352.000,0.500,0.950,0.600,1.000,S)",
        "shrine prerender: ok status in green")
    win.statusOk = false
    check(render(win) == "base.prerender|text(Done,12.000,352.000,1.000,0.450,0.450,1.000,S)",
        "shrine prerender: failed status in red")
    win.statusMsg = ""
    win.currentAction = { id = "a1", description = "Short." }
    local got = render(win)
    check(got == "base.prerender|text(a1,234.000,28.000,0.800,0.900,1.000,1.000,M)|" ..
        "text(Short.,234.000,52.000,0.850,0.850,0.880,1.000,S)", "shrine prerender: id, short text (" .. got .. ")")
    local long = "The shrine hums softly as you kneel before it and the old stones answer your call."
    win.currentAction = { id = "a1", name = "Rite", kind = "item", description = long }
    win.shrineDef.colour = { 0.1, 0.2, 0.3 }
    got = render(win)
    check(got == "base.prerender|text(Rite,234.000,28.000,0.100,0.200,0.300,1.000,M)|" ..
        "text(The shrine hums softly as you kneel before it and the ,234.000,52.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(old stones answer your call.,234.000,68.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(Item: (drag item here or pick below),234.000,92.000,0.950,0.900,0.650,1.000,S)",
        "shrine prerender: wrapped text and the item prompt (" .. got .. ")")
    win.currentAction = { id = "a1", kind = "item", description = string.rep("x", 60) }
    win.selectedPayload = named("Gem")
    got = render(win)
    check(got == "base.prerender|text(a1,234.000,28.000,0.100,0.200,0.300,1.000,M)|" ..
        "text(" .. string.rep("x", 54) .. ",234.000,52.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(xxxxxx,234.000,68.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(Item: Gem,234.000,92.000,0.950,0.900,0.650,1.000,S)",
        "shrine prerender: no space splits at 54, the item's name (" .. got .. ")")
    win.currentAction.description = nil
    win.selectedPayload = typed("Base.Rock")
    got = render(win)
    check(got == "base.prerender|text(a1,234.000,28.000,0.100,0.200,0.300,1.000,M)|" ..
        "text(,234.000,52.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(Item: Base.Rock,234.000,92.000,0.950,0.900,0.650,1.000,S)",
        "shrine prerender: no description, the item's full type (" .. got .. ")")
    win.currentAction = { id = "a2", kind = "character", description = "Call." }
    win.statusMsg, win.statusOk = "Gone", nil
    got = render(win)
    check(got == "base.prerender|text(a2,234.000,28.000,0.100,0.200,0.300,1.000,M)|" ..
        "text(Call.,234.000,52.000,0.850,0.850,0.880,1.000,S)|" ..
        "text(Select survivor to summon:,234.000,92.000,0.900,0.900,0.950,1.000,S)|" ..
        "text(Gone,12.000,352.000,1.000,0.450,0.450,1.000,S)",
        "shrine prerender: character prompt and status (" .. got .. ")")
end

-- Rare rites: the shrine window adds them when rituals at this shrine (SF_Rituals.lua) are known to the player.
local function testRites()
    require "StyleFramework/SF_Rituals"
    local UI = SF._ShrineUI
    local knows = false
    local def = SF.registerShrine("sw_altar", { name = "Altar", sprites = { "sw_altar_0" }, actions = {} })
    check(UI.ritesAction({}, def) == nil, "shrine window: no rare rites without rituals there")
    SF.registerRitualSite("sw_altar_rites", { shrine = "sw_altar" })
    SF.registerRitual("sw_rare", { sites = "sw_altar_rites", known = function() return knows end })
    check(UI.ritesAction({}, def) == nil, "shrine window: none while the player knows none")
    knows = true
    local act = UI.ritesAction({}, def)
    check(act ~= nil and act.kind == "rites" and act.site.id == "sw_altar_rites",
        "shrine window: Rare rites once a rite there is known")
end

local function testShrineUI()
    local restoreG = saver(_G, SHRINE_GLOBALS)
    local restoreSF = saver(SF, { "_ShrineUI", "openShrineUI" })
    local restorePre = saver(package.preload, SHRINE_PRELOAD)
    local restoreLoaded = saver(package.loaded, SHRINE_PRELOAD)
    for _, name in ipairs(SHRINE_PRELOAD) do package.preload[name] = function() end end
    local ok, err = pcall(function()
        shrineStubs()
        getTextOrNull = nil -- no translations here (put back after): the window's English fallbacks
        runClient("StyleFramework/SF_ShrineUI.lua", SHRINE_EVENTS)
        testRefreshItems()
        testRefreshOthers()
        testPrerender()
        testRites()
    end)
    restoreLoaded(); restorePre(); restoreSF(); restoreG()
    check(ok, "shrine window: runs without error: " .. tostring(err))
end

return function(T)
    check, SF, here = T.check, T.SF, T.here
    require "StyleFramework/SF_Abilities"
    require "StyleFramework/SF_Shrines"
    testShrineUI()
end
